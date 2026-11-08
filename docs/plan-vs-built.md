# Plan vs built — 2026-10-06

Sources: `D:/GitHub/ix64-core/sdlc/hexy/design/build-order.json` (steps, titles, doneWhen), `intent.md` l.324 ("right column as of 2026-10-06"), l.529-533 (D94-D98), `design/interface.json` (states), `design/acceptance.json`. Built: `D:/ix64-work/hexy-build/wt/batch1` @ bb839a2. Unmerged: port/dl1 @ 023fff9 (report dl1.md); port/rk1 points at 023fff9 (dl1's commit, no rk1 commit, no rk1.md); port/ly1 points at bb839a2 (no commit, no ly1.md). Gate `gate/gbb839a2/`: top 305/305 PASS, android 581/581 PASS, brain.1.log stops after one file (test_brain_bus_smoke 30/30, no TOTAL line: brain suite incomplete/unrecorded).

Note: in build-order.json the per-step `left` field is null for B1..B19; the "left" text sits inside each title ("left: ..."). Steps 1-6 (pre-B) carry `left` arrays.

## 1. Steps

| step | planned | built (main file) | gap (own "left" + code) | seen on a phone? |
|---|---|---|---|---|
| 1 brain+Q6 | brain, connectome, Q6 judge, oracle tools ported | scripts brain + tests/test_q6_pure.gd (55/55 gate) | nothing to port per left; brain gate log incomplete | no (l.324: "Nothing else ... seen") |
| 2 language+memory | mnn runtime, skill memory | ported; Teach save (ts1) | ask card dropped; moved to B5/B9/B12 | no |
| 3 senses/mesh | motion reader, add-on scanner, consents, mesh classes | partly | no native reader at time of left; moved to B3/B6 | no |
| 4 journal+economy | journal, coin web | partly; wallet in B10 | receipt chain plain, B10 signs | no |
| 5 screen | cube, six faces, chat, dials, 08 panel | ui/screen.gd (373 l.), ui/faces/*.gd | redesign by D94-D98 | faces shown A22+Fold 4 at c44e8fd (l.324) |
| 6 evolution | phases from habits | cells in scripts/creature/cell_geometry.gd; gates in B14a | phase seen on phone | no |
| B1 | brain on one clock, real time | tests/test_one_clock.gd | none in title | no |
| B2 | Android build with original plugins | android_plugin/, tests/android (581/581) | slice 3, native parity, Teach Save + ten relaunches on A22, finder model | APK installed on A22 (b2-android); 346 runs on both phones (l.324) |
| B3 | one tap, motion+compass, coarse place | Allow all, single requester | real pack heading does not follow compass; A22 checks; native parity | no |
| B4 | six lines from brain cells | merged c44e8fd | owner's word on tie rule; phones | no |
| B16 | hour's figure | pure fn + tick (wire-b) | two phones at a double-hour edge | no |
| B5 | creature, rings, chat on 01 | scripts/creature/hexy_character_3d.gd (651 l.), drive.gd (114 l.), ui/frame_rings.gd, ui/chat/chat_room.gd | name, language, back, font check | faces at c44e8fd (A22+Fold 4); cr1 creature not seen (cr1.md l.76 lists A22 cost as open) |
| B6 | mesh by itself, hopping | Nearby mesh, signed, wired | lines' history not sent (no card contract, join2) | phones link both ways, logcat hexy.wire rx (l.324) |
| B17 | birth figure asked once | Sun place + act birth_set | no birth entry in chat; zone list missing | no |
| B7 | radar wired to brain | face_connect.gd (05) | 01 glance not drawn; compass bump; blips on 3 phones | no |
| B8 | history + oracle | face_reflect.gd (07), wire-a/b, fix7 | history exchange; shake bytes unknown | no |
| B10 | skills + wallet | wallet, exchange, faces 03/04/06 | two-phone check; B8 history | no |
| B19 | add-on install from Hexy/file | nothing | not started; no criterion exists | no |
| B9 | three dials = three distances | ui/dials_band.gd (205 l.); dl1 unmerged: scripts/logic/dials/readings.gd | 10 of 18 arcs without a tick source (dl1.md); taps/marks on phones | no (dl1.md l.71 lists phone-only items) |
| B18 | match on tap by both | match rule, signed wish (mw, wg) | birth-entry card absent | no |
| B11 | shared acts, room clock | slices 1-5 (sa1..ws4) | phones | no |
| B13 | always running | b13a, b13s2; cu1 merged on dl1's base 8ccdbbc, not in batch1 | slice 3 measured, day of battery, Fold 4 | A22: 180 s off screen ok; under lock tick stops (b13s3) |
| B12 | B12a chat as Hexy, B12b act from chat | ch1, ch2: chat_room.gd | B12b: no caller of qwen.reply_to_card; speech input; first-load wait | no |
| B14 | habits, growth; six pages | hb, hm, wg; faces l1-l5 | tendency inputs absent (no oracle rig) | pages at c44e8fd only |
| B15 | release, Play, push | store texts (store2/3) | release build, key, Play account, push (owner's) | no |

## 2. States

| state | planned (interface.json) | drawn | owner 2026-10-06 | lane |
|---|---|---|---|---|
| 01 Hexy | creature, chat, rings, dials | ui/faces/face_hexy.gd (12 l.) + scripts/creature/* (cr1) | D94 "missing the original tensegrity"; D96 port whole, linked | cr1 merged bb839a2; not seen |
| 02 Live | add-ons, Sight recommendation | face_live.gd (114 l.) | D94 layout | ly1 (no commit) |
| 03 Learn | saved + offered skills | face_learn.gd (102 l.) | D94 layout | ly1 (no commit) |
| 04 Teach | six sources star | face_teach.gd (97 l.) | D94 layout | ly1 (no commit) |
| 05 Connect | Hexys on Q6, radar | face_connect.gd (258 l.) | D94 layout | ly1 (no commit) |
| 06 Share | balance, give/receive | face_share.gd (218 l.) | D94 layout | ly1 (no commit) |
| 07 Reflect | compass plate, I Ching | face_reflect.gd (198 l.) | D94 layout | ly1 (no commit); dl1 keeps reflect_dials |
| 08 Out | cube from outside, config | ui/out_panel.gd | D94 layout | ly1 (no commit) |
| chat | full-screen chatbot, chips | ui/chat/chat_room.gd (320 l.) | D94 "debug panel"; D97 full chatbot | ch2 merged c72b0e4; not seen |
| dials | Human·World·Hexy, real needles | ui/dials_band.gd | D94 "dead thing"; D98 | dl1 unmerged (023fff9) |

## 3. Acceptance (AC-P1..P6)

Tested = id string found by grep -rw under tests/ in batch1. Phone-only = heuristic: criterion text names A22/"on the phone"/"seen on" and not "test".

| group | criteria | named in a test | phone-only (heuristic) |
|---|---|---|---|
| AC-P1 | 8 | 5 | 4 |
| AC-P2 | 18 | 2 | 5 |
| AC-P3 | 19 | 5 | 9 |
| AC-P4 | 13 | 4 | 6 |
| AC-P5 | 8 | 3 | 1 |
| AC-P6 | 14 | 0 | 6 |

## 4. Summary

1. Built and gated at bb839a2: brain/Q6, clock, Android plugins, six lines, mesh, radar, history, wallet, match, shared acts slices 1-5, chat (ch1/ch2), habits, creature (cr1); top 305/305, android 581/581.
2. Brain gate at gbb839a2 recorded only one file (no TOTAL): not proven green.
3. Seen on a phone: faces at c44e8fd (A22+Fold 4), APK 346 on both, two-way link, B13 180 s off screen on A22.
4. Built, not seen: cr1 creature, ch2 chat, B4..B18 behaviour, B11 acts, B10 two-phone exchange.
5. Not built at bb839a2: B19 add-on install; B12b act from chat; birth entry (B17/B18); history exchange (B6/B8); 01 radar glance. All five built and merged since in batch7 (section 5).
6. Unmerged: dl1 (dials, 023fff9); cu1 merged only on dl1's base 8ccdbbc; rk1 and ly1 have no commits or reports.
7. Gap 1: D94 redesign — only creature and chat rounds landed; dials unmerged, layout not started.
8. Gap 2: tests name few AC ids (P6 0/14, P2 2/18); most acceptance proof rests on phones never checked.
9. Gap 3: under the lock the app stops (b13s3); "always running" rests on cu1, unmeasured.
10. B15 release, key, Play, push: owner's, not started.

## 5. Missing pieces (pass 7, batch7 @ 88c243f)

| piece | built in | commit (merge) | still open |
|---|---|---|---|
| B19 add-on install | ad2: inbox file + Hexy near, hash + manifest, nothing runs before the install chip | 88c243f (fix 8e88188) | signing and sandbox after the yes (owner's, B19 question); one file per add-on; phones |
| B12b act from chat | cr2: one proposed act per reply as a chip; offline the lowest line's act (D30) | efaa41a | no chip for thoughts; no habit act; phones |
| birth entry (B17/B18) | bd1 (+ ix1 tests): date, hour, place in the chat, bounded 120 years | b755f82 (ix1 5af8fcf) | no zone list (named place asks +HH:MM); asked from 07's dial only = ix2 in flight; phones |
| history exchange (B6/B8) | hx1: signed history card hourly, 32 Hexys, 7 days kept, 1 day shown | c187ac2 | score does not read cards; two phones on a real link |
| 01 radar glance (B7) | rg1: blips at 01's disc rim, tap opens 05 | 00c23e6 | blips onto the hour ring = ix2 in flight; phones |
