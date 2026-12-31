#include <jni.h>
#include "llama.h"

#include <chrono>
#include <memory>
#include <string>
#include <vector>

using Clock = std::chrono::steady_clock;

namespace {
std::string bytes(JNIEnv *env, jbyteArray input) {
    std::string output(env->GetArrayLength(input), '\0');
    env->GetByteArrayRegion(input, 0, output.size(), reinterpret_cast<jbyte *>(output.data()));
    return output;
}

bool expired(void *data) {
    return Clock::now() >= *static_cast<const Clock::time_point *>(data);
}

std::string rewrite(const std::string &path, const std::string &prompt) {
    llama_log_set([](ggml_log_level, const char *, void *) {}, nullptr);
    auto params = llama_model_default_params();
    params.n_gpu_layers = 0;
    std::unique_ptr<llama_model, decltype(&llama_model_free)> model(
        llama_model_load_from_file(path.c_str(), params), llama_model_free);
    if (!model) return {};

    constexpr int contextSize = 2048;
    constexpr int generationLimit = 384;
    const auto *vocab = llama_model_get_vocab(model.get());
    std::vector<llama_token> tokens(contextSize - generationLimit);
    const int count = llama_tokenize(vocab, prompt.data(), prompt.size(), tokens.data(), tokens.size(), false, true);
    if (count <= 0) return {};

    auto ctxParams = llama_context_default_params();
    ctxParams.n_ctx = contextSize;
    ctxParams.n_batch = contextSize;
    ctxParams.n_threads = 3;
    ctxParams.n_threads_batch = 3;
    auto deadline = Clock::now() + std::chrono::seconds(15);
    ctxParams.abort_callback = expired;
    ctxParams.abort_callback_data = &deadline;
    std::unique_ptr<llama_context, decltype(&llama_free)> context(
        llama_init_from_model(model.get(), ctxParams), llama_free);
    if (!context) return {};

    std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)> sampler(llama_sampler_init_greedy(), llama_sampler_free);
    auto batch = llama_batch_get_one(tokens.data(), count);
    std::string output;
    for (int step = 0; step < generationLimit; ++step) {
        if (expired(&deadline) || llama_decode(context.get(), batch) != 0) return {};
        tokens.front() = llama_sampler_sample(sampler.get(), context.get(), -1);
        if (llama_vocab_is_eog(vocab, tokens.front())) return output;
        char piece[256];
        const int length = llama_token_to_piece(vocab, tokens.front(), piece, sizeof(piece), 0, false);
        if (length < 0 || output.size() + length > 8192) return {};
        output.append(piece, length);
        batch = llama_batch_get_one(tokens.data(), 1);
    }
    return {};
}
}

extern "C" JNIEXPORT jbyteArray JNICALL
Java_ly_anoma_hex_gari_GariLocalWriter_nativeRewrite(JNIEnv *env, jobject, jbyteArray file, jbyteArray input) {
    try {
        const auto output = rewrite(bytes(env, file), bytes(env, input));
        if (output.empty()) return nullptr;
        auto result = env->NewByteArray(output.size());
        if (result) env->SetByteArrayRegion(result, 0, output.size(), reinterpret_cast<const jbyte *>(output.data()));
        return result;
    } catch (const std::exception &) {
        return nullptr;
    }
}
