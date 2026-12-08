import simd

extension DotScopePalette {
    static func palette(isDark: Bool, pose: DotScopePose, saturation: Float = 1.0) -> DotScopePalette {
        // Jot's amber (`JotLedger`) while listening, a paler one while transcribing.
        let you = isDark
            ? SIMD3<Float>(1.00, 0.72, 0.10)
            : SIMD3<Float>(0.72, 0.50, 0.04)
        let youCore = isDark
            ? SIMD3<Float>(1.00, 0.86, 0.50)
            : SIMD3<Float>(0.52, 0.36, 0.02)
        let agent = isDark
            ? SIMD3<Float>(0.85, 0.75, 0.54)
            : SIMD3<Float>(0.50, 0.42, 0.26)
        let agentCore = isDark
            ? SIMD3<Float>(0.97, 0.92, 0.80)
            : SIMD3<Float>(0.34, 0.28, 0.16)
        let coral = isDark
            ? SIMD3<Float>(1.00, 0.38, 0.31)
            : SIMD3<Float>(0.82, 0.24, 0.20)
        let coralCore = isDark
            ? SIMD3<Float>(1.00, 0.66, 0.60)
            : SIMD3<Float>(0.64, 0.14, 0.12)

        func mix3(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
            a + (b - a) * t
        }

        func sat(_ c: SIMD3<Float>, _ amount: Float) -> SIMD3<Float> {
            let luma = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
            let out = SIMD3<Float>(luma, luma, luma) + (c - SIMD3<Float>(luma, luma, luma)) * amount
            return SIMD3<Float>(
                min(1.0, max(0.0, out.x)),
                min(1.0, max(0.0, out.y)),
                min(1.0, max(0.0, out.z))
            )
        }

        let base = mix3(mix3(you, agent, pose.cool), coral, pose.fail)
        let core = mix3(mix3(youCore, agentCore, pose.cool), coralCore, pose.fail)

        return DotScopePalette(
            base: sat(base, saturation),
            core: sat(core, saturation),
            plate: isDark
                ? SIMD4<Float>(17.0 / 255.0, 18.0 / 255.0, 22.0 / 255.0, 0.92)
                : SIMD4<Float>(0.94, 0.95, 0.97, 0.92),
            rim: isDark
                ? SIMD4<Float>(1.0, 1.0, 1.0, 0.04)
                : SIMD4<Float>(0.0, 0.0, 0.0, 0.04),
            shadow: SIMD4<Float>(0.0, 0.0, 0.0, isDark ? 0.22 : 0.10)
        )
    }

    static func strip(isDark: Bool, pose: DotScopePose, saturation: Float = 1.0) -> DotScopePalette {
        func mix3(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }
        let clear = SIMD4<Float>(0, 0, 0, 0)
        guard isDark else {
            let coral = SIMD3<Float>(0.82, 0.22, 0.18)
            return DotScopePalette(
                base: mix3(SIMD3<Float>(1.00, 0.72, 0.10), coral, pose.fail),
                core: mix3(SIMD3<Float>(1.00, 0.86, 0.50), coral, pose.fail),
                plate: clear, rim: clear, shadow: clear
            )
        }
        func sat(_ c: SIMD3<Float>) -> SIMD3<Float> {
            let l = SIMD3<Float>(repeating: 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z)
            return pointwiseMin(pointwiseMax(l + (c - l) * saturation, SIMD3<Float>(repeating: 0)), SIMD3<Float>(repeating: 1))
        }
        let you = SIMD3<Float>(1.00, 0.72, 0.10)
        let youCore = SIMD3<Float>(1.00, 0.86, 0.50)
        let agent = SIMD3<Float>(0.85, 0.75, 0.54)
        let agentCore = SIMD3<Float>(0.97, 0.92, 0.80)
        return DotScopePalette(
            base: sat(mix3(mix3(you, agent, pose.cool), SIMD3<Float>(1.0, 0.38, 0.31), pose.fail)),
            core: sat(mix3(mix3(youCore, agentCore, pose.cool), SIMD3<Float>(1.0, 0.66, 0.6), pose.fail)),
            plate: clear, rim: clear, shadow: clear
        )
    }
}
