# Nightly correction review log

This repository is public, so entries carry no dictated words or names. The words and
reasons are on the server, root only: `/var/lib/jot-dictation/review/` and the published
profile's `why`.

## 2026-12-11

- Read 17 dictations, 5 word-level corrections in 3 of them: 2 mishearings, 2 style
  (numbers as digits), 1 rewording.
- Speech list, first publication (revision `fdf3560a`), 3 terms: one from his correction of
  a name; two names written wrongly in dictations he did not correct, where the context
  leaves no doubt. The other mishearing was a one-off number, not a name: left out. Next
  run: read the swaps each term made and remove any that replaced a right word.
- Rewrite prompt unchanged: one dictation shows the number preference, and none of the 17
  used My style.
- Script guess agreed with the review on 4 of 5.

## 2026-12-12

- 8 new dictations, 4 word-level corrections in 2: one text replaced wholesale while testing
  spoken instructions (rewording), one typing slip (spelling). No mishearings.
- Speech list unchanged (3 terms). It ran on all 8 dictations and made 0 swaps, so nothing
  to remove. Rewrite prompt unchanged: no style corrections.
- Script guess agreed with the review on 3 of 4 (it read a typing slip as a mishearing);
  running total 7 of 9.

## 2026-12-14

- 6 new dictations, 1 word-level correction: a short word added at the end (rewording).
  No mishearings, no style corrections.
- Speech list unchanged (3 terms): it ran on all 6 dictations and made 0 swaps. Rewrite prompt
  unchanged.
- Script guess agreed with the review on 1 of 1; running total 8 of 10. Too early to retire.

## 2026-12-15

- 5 new dictations, 1 word-level correction: the filler word "like" deleted once (a style
  preference, one example so far: watch for it repeating before touching the rewrite prompt).
  No mishearings.
- Speech list unchanged (3 terms): it ran on all 5 dictations and made 0 swaps. Rewrite prompt
  unchanged.
- Script guess agreed with the review on 0 of 1 (it calls a deletion rewording); running total
  8 of 11.

## 2026-12-16

- 9 new dictations, 2 word-level corrections: 1 mishearing (a three-letter slang word, heard as
  a real word; he had also typed it into a dictation on 12-14), 1 rewording.
- Speech list: added that word with the misheard form (revision `a011adbc`, now 4 terms). The
  earlier 3 terms made 0 swaps in 22 dictations. Next run: read the new term's swaps; a real
  word as the heard form can wrongly swap, so remove it if it does. (The published reason
  names the wrong dictation for the earlier typing: it was 4025860c.)
- Rewrite prompt unchanged: no style corrections.
- Script guess agreed 2 of 2; running total 10 of 13.

## 2026-12-20

- No new dictations; 2 corrections arrived late on one from 12-18: a two-word phrase heard
  where a common word was meant (mishearing, a one-off, not a name) and a repeated sentence
  deleted (rewording).
- Speech list unchanged (4 terms): a common word is not worth a place on a list with a swap
  risk; add it if it repeats. No swaps recorded since the last addition. Rewrite prompt
  unchanged.
- Script guess agreed 1 of 2; running total 11 of 15.

## 2026-12-24

- No new dictations; 1 late correction on an older dictation: a three-letter tech abbreviation
  heard one letter off (mishearing, a one-off).
- Speech list unchanged (4 terms): add the abbreviation if it repeats. Rewrite prompt unchanged.
- Script guess agreed 1 of 1; running total 12 of 16.

## 2026-12-31

- 2 new corrections: a word he meant but mistyped while fixing a mishearing of a common word
  (spelling; the guess called it a mishearing), and a person's name heard one vowel off
  (mishearing).
- Speech list: added that name with its misheard form (revision `e1523dd5`, now 5 terms). Across
  all dictations the list has run on, it has made 0 swaps, so nothing to remove. Rewrite prompt
  unchanged.
- Script guess agreed 0 of 2 (it swapped the two kinds); running total 12 of 18. Corrects the
  first version of this entry. Note: the health report timed out once on
  12-30; the correction script alone is enough for the nightly decision.

## 2027-01-01

- 6 new corrections: 3 mishearings (two person names, one phrase), 3 rewordings (a repeated
  word and two deleted phrases).
- Speech list: added one of the two names (now 6 terms). The other was left out: its corrected
  form is a shortened version of a longer spelling he dictated correctly elsewhere, so the list
  entry could wrongly shorten that one. Decide when it repeats. Phrase mishearing left out.
  No swaps so far. Rewrite prompt unchanged.
- Script guess agreed 3 of 6; running total 15 of 24.
