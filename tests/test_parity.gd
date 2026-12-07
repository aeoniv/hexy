extends SceneTree
## PARITY LEDGER: tests/parity/parity.json accounts for every GREEN test of
## the frozen source (seeded from sdlc/hexy/baseline.json by
## tools/parity_seed.py), and every test here is accounted for by it.
##
## FAIL when
##   - the ledger is missing, unreadable, or its entry count differs from
##     frozen_green, or a frozen file appears twice;
##   - an entry is malformed: frozen not "tests/<x>.gd", tech unknown, status
##     not ported|deferred|dropped|todo, an unknown key, `here` on a non-ported
##     entry, `reason` on a ported/todo entry;
##   - a ported entry's `here` is not a runner-collected test path or the file
##     does not exist;
##   - a deferred/dropped entry has no reason;
##   - a test file the runner would collect (tests/**/test_*.gd,
##     tests/acceptance/*.gd) is named by no ported entry -- except the guard
##     tests themselves and test_ring.
## SPLIT PARTS. A frozen file that is mostly pure but has a section needing a
## load this layer forbids is ported under its own name and the rest is a
## PART entry: {frozen: "tests/<parent stem>_<part>.gd", split_of: "tests/<parent>.gd",
## status, reason?}. A part is not a frozen file of its own, so parts are not
## counted against frozen_green; split_of must name a non-part entry of the
## ledger and the part's name must extend that entry's stem with "_<part>".
## `todo` never fails. Whether a ported test is GREEN is the runner's job:
## nothing is run from here.
## Negative controls prove each detector fires before trusting its silence.

const LEDGER: String = "res://tests/parity/parity.json"
const TESTS_ROOT: String = "res://tests"
const ACCEPTANCE_DIR: String = "res://tests/acceptance"
const STATUSES: PackedStringArray = ["ported", "deferred", "dropped", "todo"]
const TECHS: PackedStringArray = ["senses", "brain", "q6", "voice", "mesh", "journal", "shell", "other"]
const KEYS: PackedStringArray = ["frozen", "tech", "status", "here", "reason", "split_of"]
## Tests that belong to this repo, not to the frozen source.
const OWN: PackedStringArray = [
	"res://tests/brain/test_brain_pump.gd",  # (b186) own test of the week's new design
	"res://tests/creature/test_cast_target.gd",  # (b186) own test of the week's new design
	"res://tests/creature/test_lung_trail.gd",  # (b186) own test of the week's new design
	"res://tests/creature/test_tail_on_screen.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_cast_engine.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_explore.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_forms.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_game_flow.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_game_words.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_gemini_vault.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_hd_profile.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_meridian.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_progress.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_quest.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_sign_poses.gd",  # (b186) own test of the week's new design
	"res://tests/integration/test_pose_learn.gd",  # (b186) own test of the week's new design
	"res://tests/mesh/test_chirp_retry.gd",  # (b186) own test of the week's new design
	"res://tests/mesh/test_peek.gd",  # (b186) own test of the week's new design
	"res://tests/game/test_game_first.gd",  # (b186) game commands reach the game first
	"res://tests/integration/test_wire_slow.gd",  # (b186) the ring's slow reads once a second
	"res://tests/mesh/test_sign_async.gd",
	"res://tests/game/test_bond_once.gd",
	"res://tests/mesh/test_ble_thin.gd",
	"res://tests/ui/test_face_fillable.gd",  # (b194) degenerate polygons are not filled  # (b194) routine traffic thinned over BLE
	"res://tests/mesh/test_meet_replan.gd",  # (b192) a past meeting is planned again
	"res://tests/integration/test_song_held.gd",  # (b197) the own song scan keeps its bytes
	"res://tests/body/test_static_pose.gd",  # (b204) static pose, the board, practise, forms
	"res://tests/journey/test_journey.gd",  # (b205) the game path, Rave-wheel order
	"res://tests/ui/test_shell_ring.gd",  # (b205) the shell ring, commands found, first contact
	"res://tests/ui/test_ring_labels.gd",  # (b206) ring cell labels fit their hexagons
	"res://tests/body/test_pose_rate.gd",  # (b206) ixbody/9 pose rate: GPU/CPU, lite, gating, proof line
	"res://tests/ui/test_shell_a2.gd",  # (b205a2) ring redraw on change, camera line, no generic chips, gold dot, Hexy size
	"res://tests/integration/test_live_a3.gd",  # (b205a3) gestures at 5-9 fps, gold cells, skeleton in the disc, one chat line
	"res://tests/integration/test_practice_ring.gd",  # (b205b) Teach practice + Learn capture on the ring
	"res://tests/integration/test_practice_match.gd",  # (b205b2) Teach match fair to a phone camera, ghost on target
	"res://tests/integration/test_practice_body.gd",  # (b205b fix) Teach/Learn keep the body sense on; no on/off fight
	"res://tests/integration/test_social_ring.gd",  # (b205c) Connect remote + meet step, Share seats + ask, Reflect wheel on the ring
	"res://tests/integration/test_song_first_play.gd",  # (b198) the first song play plays
	"res://tests/ui/test_radar_friend.gd",  # (b190) the friend visible on the radar
	"res://tests/logic/lens/test_room_pin_said.gd",  # (b190) a pin said only once held  # (b190) bond quest once per peer per day
	"res://tests/ui/test_cast_taps.gd",  # (b190) cells take taps while Hexy casts  # (b188) envelopes signed off the main thread
	"res://tests/perf/test_tick_spread.gd",  # (b186) own test of the week's new design
	"res://tests/port/test_agent_loop_smoke.gd",  # (port batch 7) ix64-hexy tests/agent_loop_smoke.gd, not the frozen source
	"res://tests/port/test_fsm_smoke.gd",  # (port batch 7) ix64-hexy tests/fsm_smoke.gd, not the frozen source
	"res://tests/port/test_agent_chat.gd",  # (port batch 7) own test of the agent behind the chat
	"res://tests/port/test_inside_dashboard_smoke.gd",  # (port batch 6) ix64-hexy tests/inside_dashboard_smoke.gd, not the frozen source
	"res://tests/port/test_learn_inside.gd",  # (port batch 6) own test of the Learn inside dashboard wiring
	"res://tests/port/test_hexagram_smoke.gd",  # (port batch 5) ix64-hexy tests/hexagram_smoke.gd, not the frozen source
	"res://tests/port/test_cast_smoke.gd",  # (port batch 5) ix64-hexy tests/cast_smoke.gd, not the frozen source
	"res://tests/port/test_mandala_smoke.gd",  # (port batch 5) ix64-hexy tests/mandala_smoke.gd, not the frozen source
	"res://tests/port/test_mandala_words_smoke.gd",  # (port batch 5) ix64-hexy tests/mandala_words_smoke.gd, not the frozen source
	"res://tests/port/test_oracle_surface_smoke.gd",  # (port batch 5) ix64-hexy tests/oracle_surface_smoke.gd, not the frozen source
	"res://tests/port/test_reflect_oracle.gd",  # (port batch 5) own test of the Reflect oracle wiring
	"res://tests/port/test_find_pulse_smoke.gd",  # (port batch 4) ix64-hexy tests/find_pulse_smoke.gd, not the frozen source
	"res://tests/port/test_see_screen_smoke.gd",  # (port batch 4) ix64-hexy tests/screen_smoke.gd, not the frozen source
	"res://tests/port/test_lens_smoke.gd",  # (port batch 4) ix64-hexy tests/lens_smoke.gd, not the frozen source
	"res://tests/port/test_teach_find.gd",  # (port batch 4) own test of the Teach find wiring
	"res://tests/port/test_net_shell_wiring.gd",  # (port batch 2) own test of the port shell and the P2P cam road
	"res://tests/integration/test_engine_switch.gd",  # (h2h) own test of the engine switch, one take road, one lock, one router
	"res://tests/integration/test_native_quiet.gd",  # (h2h fix) own test: native engines keep the original lanes off the mesh and the lock
	"res://tests/port/test_cam_haul_smoke.gd",  # (port batch 2) ix64-hexy tests/cam_haul_smoke.gd, not the frozen source
	"res://tests/port/test_chirp_smoke.gd",  # (port batch 2) ix64-hexy tests/chirp_smoke.gd, not the frozen source
	"res://tests/port/test_chirp_sync_smoke.gd",  # (port batch 2) ix64-hexy tests/chirp_sync_smoke.gd, not the frozen source
	"res://tests/port/test_find_smoke.gd",  # (port batch 2) ix64-hexy tests/find_smoke.gd, not the frozen source
	"res://tests/port/test_hexcam_smoke.gd",  # (port batch 2) ix64-hexy tests/hexcam_smoke.gd, not the frozen source
	"res://tests/port/test_room_anchor_smoke.gd",  # (port batch 2) ix64-hexy tests/room_anchor_smoke.gd, not the frozen source
	"res://tests/port/test_room_file_smoke.gd",  # (port batch 2) ix64-hexy tests/room_file_smoke.gd, not the frozen source
	"res://tests/port/test_session_reel_smoke.gd",  # (port batch 2) ix64-hexy tests/session_reel_smoke.gd, not the frozen source
	"res://tests/port/test_track_pool_smoke.gd",  # (port batch 2) ix64-hexy tests/track_pool_smoke.gd, not the frozen source
	"res://tests/port/test_vision_smoke.gd",  # (port batch 2) ix64-hexy tests/vision_smoke.gd, not the frozen source
	"res://tests/port/test_window_smoke.gd",  # (port batch 2) ix64-hexy tests/window_smoke.gd, not the frozen source
	"res://tests/port/test_radar_smoke.gd",  # (port batch 1) ix64-hexy tests/radar_smoke.gd, not the frozen source
	"res://tests/port/test_ask_sheet_smoke.gd",  # (port batch 1) ix64-hexy tests/ask_sheet_smoke.gd, not the frozen source
	"res://tests/port/test_live_stream_smoke.gd",  # (port batch 1) ix64-hexy tests/live_stream_smoke.gd, not the frozen source
	"res://tests/port/test_ear_smoke.gd",  # (port batch 1) ix64-hexy tests/ear_smoke.gd, not the frozen source
	"res://tests/port/test_clock_graph_smoke.gd",  # (port batch 1) ix64-hexy tests/chirp_sync_smoke.gd (ClockGraph sections), not the frozen source
	"res://tests/integration/test_reflect_pair.gd",
	"res://tests/integration/test_reflect_forecast.gd",
	"res://tests/integration/test_radar_truth.gd",
	"res://tests/integration/test_pay_pair.gd",
	"res://tests/test_spine.gd",
	"res://tests/integration/test_birth_city.gd",
	"res://tests/integration/test_chat_always.gd",
	"res://tests/journal/test_song_store.gd",
	"res://tests/integration/test_shot_pair.gd",
	"res://tests/integration/test_shot_button.gd",
	"res://tests/integration/test_social_pair.gd",
	"res://tests/integration/test_radar_bright.gd",
	"res://tests/integration/test_radar_fast.gd",
	"res://tests/senses/test_near_silent.gd",
	"res://tests/integration/test_card_defaults.gd",
	"res://tests/integration/test_social_place.gd",
	"res://tests/journal/test_social_skill.gd",
	"res://tests/mesh/test_phone_clock.gd",
	"res://tests/ui/test_hit_table.gd",
	"res://tests/journal/test_feed_history.gd",
	"res://tests/brain/test_heading_wedge_0.gd",
	"res://tests/brain/test_heading_wedge_1.gd",
	"res://tests/brain/test_heading_wedge_2.gd",
	"res://tests/brain/test_heading_wedge_3.gd",
	"res://tests/brain/test_heading_wedge_4.gd",
	"res://tests/brain/test_heading_wedge_5.gd",
	"res://tests/brain/test_heading_wedge_6.gd",
	"res://tests/brain/test_heading_wedge_7.gd",
	"res://tests/brain/test_line_sources.gd",
	"res://tests/mesh/test_room_clock.gd",
	"res://tests/mesh/test_air_clock.gd",  # (ck1) the pair clock out of air
	"res://tests/integration/test_chirp_pair.gd",  # (ck1) two phones chirp at the start of a rhythm
	"res://tests/integration/test_rhythm_coin.gd",  # (ck4) a judged rhythm's receipt carries its frame and mints
	"res://tests/integration/test_offscreen.gd",
	"res://tests/integration/test_replay.gd",
	"res://tests/senses/test_motion_seam.gd",
	"res://tests/senses/test_steps.gd",
	"res://tests/integration/test_walk_cadence.gd",  # (sf1, sf2) a walk on screen reads a cadence through the view's frames
	"res://tests/mesh/test_keep_radios.gd",
	"res://tests/senses/test_keep_adapter.gd",
	"res://tests/senses/test_keep_step.gd",
	"res://tests/mesh/test_gathering.gd",
	"res://tests/creature/test_pack_swap_scratch.gd",
	"res://tests/creature/test_geometry.gd",
	"res://tests/creature/test_growth.gd",
	"res://tests/creature/test_stage.gd",
	"res://tests/ui/test_creature_tensegrity.gd",
	"res://tests/ui/test_layout.gd",
	"res://tests/test_parity.gd",
	"res://tests/test_layers.gd",
	"res://tests/test_q6_pure.gd",
	"res://tests/test_ring.gd",
	"res://tests/brain/test_oracle_manifest_reader.gd",
	"res://tests/journal/test_store_hand_ins.gd",
	"res://tests/mesh/test_mesh_hand_ins.gd",
	"res://tests/mesh/test_mesh_peer_start.gd",
	"res://tests/mesh/test_no_surprise_network.gd",
	"res://tests/mesh/test_mesh_line.gd",
	"res://tests/mesh/test_link_exchange.gd",
	"res://tests/voice/test_voice_hand_ins.gd",
	"res://tests/voice/test_no_voice.gd",
	"res://tests/voice/test_offline.gd",
	"res://tests/test_shell_wiring.gd",
	"res://tests/integration/test_config_hand_ins.gd",
	"res://tests/q6/test_q6_geodesic.gd",
	"res://tests/senses/test_senses_signals.gd",
	"res://tests/integration/test_ring_live.gd",
	"res://tests/integration/test_config_drawer.gd",
	"res://tests/integration/test_clean_exit.gd",
	"res://tests/integration/test_screen.gd",
	"res://tests/senses/test_addon_lines.gd",
	"res://tests/integration/test_tick_frame.gd",
	"res://tests/integration/test_allow_all.gd",
	"res://tests/integration/test_sensed_act.gd",
	"res://tests/integration/test_learn_teach.gd",
	"res://tests/integration/test_learn_save.gd",
	# (gd2) Learn by auto capture (the original's motion-gated windows) and the sense card
	"res://tests/integration/test_learn_auto.gd",
	"res://tests/ui/test_sense_card.gd",
	# (gd3) a saved skill triggers something: the watcher, ask then fire, the triggers' roads
	"res://tests/integration/test_skill_trigger.gd",
	# (gd4) every sense the phone has: the readers, state skills (enter / exit), Hexy quiet
	"res://tests/integration/test_state_skill.gd",
	"res://tests/senses/test_readers.gd",
	# (gd5) the rule card: Do it now tries, before -> after, THEN required, on / off, forget
	"res://tests/integration/test_rule_card.gd",
	# (gd6) the together coin and the rules' daily coach
	"res://tests/integration/test_together_skill.gd",
	"res://tests/integration/test_together_coin.gd",
	"res://tests/integration/test_teach_habit.gd",
	# (gd6 fix) the gesture try: one excursion over the room, the tap ignored
	"res://tests/integration/test_gesture_try.gd",
	# (gd6 fix) a rhythm never fails for want of a cadence
	"res://tests/integration/test_rhythm_always.gd",
	# (gd6 fix) the song always plays (Hexy's tune), a song ends, the pose text guard
	"res://tests/integration/test_song_tune.gd",
	# (gd6, builds 768 and 770) the plain Nearby options, relink after a disconnect, a song waits for a link
	"res://tests/mesh/test_plain_options.gd",
	"res://tests/mesh/test_relink.gd",
	"res://tests/integration/test_song_pending.gd",
	"res://tests/integration/test_song_linked.gd",
	"res://tests/integration/test_song_sync.gd",
	"res://tests/integration/test_song_cue_wait.gd",
	"res://tests/integration/test_song_transfer.gd",
	"res://tests/integration/test_song_step.gd",
	"res://tests/ui/test_share_refactor.gd",
	"res://tests/ui/test_connect_refactor.gd",
	"res://tests/integration/test_leave_settings.gd",
	"res://tests/integration/test_mesh_actions.gd",
	"res://tests/integration/test_download_packs.gd",
	"res://tests/integration/test_prompt_ack.gd",
	"res://tests/mesh/test_mesh_bounds.gd",
	"res://tests/brain/test_ffbrain_lines.gd",
	# (B1 slice 3, fix-pack) the pack inside the app, first launch, old skills
	"res://tests/integration/test_pack_install.gd",
	# the chat voice wiring
	"res://tests/integration/test_chat_voice.gd",
	# the keep adapter
	"res://tests/senses/test_keep_adapter.gd",
	# (batch1 fix 2) the pack swap killed at each point leaves a usable pack
	"res://tests/integration/test_pack_swap.gd",
	# (B1 clock and stepper)
	"res://tests/test_one_clock.gd",
	"res://tests/senses/test_clock_frame.gd",
	"res://tests/senses/test_clock_stamps.gd",
	"res://tests/brain/test_brain_realtime.gd",
	"res://tests/brain/test_brain_still_realpack.gd",
	# build-order B2 (the Android build): the port's own, no frozen source test
	"res://tests/android/test_android_manifest.gd",
	"res://tests/android/test_manifest_patch.gd",
	"res://tests/android/test_aar_preflight.gd",
	"res://tests/android/test_release_preset.gd",
	"res://tests/android/test_version_stamp.gd",
	"res://tests/android/test_plugin_versions.gd",
	"res://tests/android/test_apk_pack.gd",
	# (pv2) every native library of the APK aligned to 16 KB pages
	"res://tests/android/test_native_alignment.gd",
	"res://tests/voice/test_plugin_seam_traps.gd",
	# build-order B3 (one tap; motion and compass into the brain): the port's own
	"res://tests/integration/test_motion_brain.gd",
	"res://tests/integration/test_single_requester.gd",
	# build-order B16 (the hour's figure, pure part): the port's own, no frozen source test
	"res://tests/q6/test_hour_figure.gd",
	# build-order B17 / B18 (birth figure and match, pure parts)
	"res://tests/q6/test_birth_figure.gd",
	"res://tests/q6/test_match_rule.gd",
	# build-order B9 (the three distances, pure part)
	"res://tests/q6/test_dials_pure.gd",
	# (shots) the walk the picture tool takes through the eight states: the port's own
	"res://tests/tools/test_shots_plan.gd",
	# build-order B10 (the wallet's web of signed entries, pure part)
	"res://tests/journal/test_wallet.gd",
	"res://tests/journal/test_wallet_merge.gd",
	"res://tests/journal/test_wallet_trust.gd",
	# build-order B8 (the lines' history and the oracle, pure part)
	"res://tests/q6/test_oracle_forecast.gd",
	"res://tests/journal/test_lines_history.gd",
	# build-order B12a (the voice model gate and its download, pure parts): the port's own.
	# test_model_fetch.gd keeps its ledger entry (the frozen finder test it began as) but is now
	# a new test of the new fetch
	"res://tests/voice/test_model_store_gate.gd",
	"res://tests/voice/test_model_fetch.gd",
	# (ad1) the original's script add-ons carried back (hexy_baro, hexy_wificsi, hexy_ecoloc,
	# hexy_example; intent.md D91): the frozen tests of these add-ons, ported with controls. Their
	# ledger entries (baro, wificsi deferred; ecoloc dropped; the example half of the bus test, a
	# split part) still say "not ported"; the records are the coordinator's to correct
	"res://tests/senses/test_addon_baro.gd",
	"res://tests/senses/test_addon_wificsi.gd",
	"res://tests/senses/test_addon_ecoloc.gd",
	"res://tests/senses/test_addon_bus_example.gd",
	"res://tests/brain/test_partial_body.gd",
	"res://tests/senses/test_addon_reading_isolation.gd",
	# (wire-s) the screen model split by face: the golden of its views, and one test per face (moved out of test_screen.gd)
	"res://tests/integration/test_model_split.gd",
	"res://tests/integration/test_face_hexy.gd",
	"res://tests/integration/test_face_live.gd",
	"res://tests/integration/test_face_teach.gd",
	"res://tests/integration/test_face_learn.gd",
	"res://tests/integration/test_learn_slots.gd",  # (gd6) Learn: six skill slots, one pipe, stop
	"res://tests/integration/test_face_connect.gd",
	"res://tests/integration/test_face_share.gd",
	"res://tests/integration/test_face_reflect.gd",
	"res://tests/integration/test_reflect_wheel.gd",
	"res://tests/integration/test_face_out.gd",
	# (wire-s) the tests the other wiring lanes of this wave create (a path in OWN need not exist yet): the kit in ui/ and the wiring in the shell
	"res://tests/ui/test_frame_geometry.gd",
	"res://tests/ui/test_hex_handle.gd",
	"res://tests/ui/test_frame_rings.gd",
	"res://tests/ui/test_hex_grid.gd",  # (sh1) the one honeycomb, the Gray wedges, the vector equilibrium glyph
	"res://tests/ui/test_gestures.gd",
	"res://tests/integration/test_wiring_mesh.gd",
	"res://tests/integration/test_wiring_wallet.gd",
	"res://tests/integration/test_wiring_seats.gd",
	"res://tests/integration/test_wiring_addons.gd",
	"res://tests/integration/test_wiring_download.gd",
	"res://tests/integration/test_wiring_time.gd",
	"res://tests/integration/test_together_wire.gd",
	"res://tests/integration/test_rhythm_pair.gd",
	"res://tests/integration/test_learn_pair.gd",
	"res://tests/integration/test_teach_pair.gd",
	"res://tests/integration/test_body_pair.gd",  # (lb1) Live = BODY between two phones
	"res://tests/senses/test_body_read.gd",  # (lb1) posture and mood words from landmark geometry
	"res://tests/integration/test_song_wire.gd",
	"res://tests/integration/test_song_pair.gd",
	"res://tests/integration/test_rhythm_pair.gd",
	# (ws3) the shot together wired, and the mesh's room-clock readings
	"res://tests/integration/test_shot_wire.gd",
	# (2026-12-07, owner) the shot's ask: the other phone answers before any camera warms
	"res://tests/integration/test_shot_ask_pair.gd",
	"res://tests/mesh/test_mesh.gd",
	# the tests of the face lanes, the chat stream and the next pure lanes (a path in OWN need not exist yet)
	# (dl1) the dials as readings
	"res://tests/ui/test_dials_band.gd",
	"res://tests/logic/test_dial_readings.gd",
	"res://tests/q6/test_pacing_judge.gd",  # (lg1) Pacing chooses the moving line
	"res://tests/brain/test_fly_conductance.gd",  # (lg1) the conductance matrix restored
	"res://tests/mesh/test_addon_agree.gd",  # (lg1) the add-on handshake agree
	"res://tests/senses/test_ixmnn_adapter.gd",
	"res://tests/integration/test_stream_rules.gd",
	"res://tests/ui/test_chat_state.gd",  # (ch2) the chat as a chatbot
	"res://tests/q6/test_birth_entry.gd",  # (bd1) the birth as typed in the chat
	"res://tests/integration/test_birth_city.gd",  # (bc1) the city as part of that birth
	"res://tests/integration/test_chat_always.gd",  # (f1) chat and its proof lines
	"res://tests/journal/test_song_store.gd",  # (sp1) the song picker
	"res://tests/ui/test_hit_table.gd",  # (f1) the handles in the phone log
	"res://tests/voice/test_reply_act.gd",  # (cr2) Hexy acts from the chat
	"res://tests/integration/test_face_order.gd",  # (bg1) the swipe through the eight faces
	"res://tests/creature/test_rest_breath.gd",  # (bg1) the creature breathes at rest
	"res://tests/integration/test_frame_model.gd",
	"res://tests/ui/test_scene_host.gd",
	"res://tests/ui/test_face_hexy_draw.gd",
	"res://tests/ui/test_face_live_draw.gd",
	"res://tests/ui/test_live_build.gd",  # (lv1) Live: dials bound, disc, fill, push, style
	"res://tests/ui/test_face_teach_draw.gd",
	"res://tests/ui/test_face_learn_draw.gd",
	"res://tests/ui/test_teach_learn_offer.gd",
	"res://tests/ui/test_face_connect_draw.gd",
	"res://tests/ui/test_face_share_draw.gd",
	"res://tests/ui/test_face_reflect_draw.gd",
	"res://tests/ui/test_face_out_draw.gd",
	"res://tests/ui/test_rd_build_sheet.gd",  # (rd2) the RD build page, opened from 08
	"res://tests/integration/test_wiring_history.gd",
	"res://tests/mesh/test_history_exchange.gd",  # (hx1) the history cards between phones
	"res://tests/journal/test_history_card.gd",  # (hx1) the card contract and the store
	"res://tests/mesh/test_act_session.gd",
	"res://tests/mesh/test_beat.gd",
	"res://tests/mesh/test_shot_gate.gd",
	"res://tests/mesh/test_clean.gd",
	"res://tests/mesh/test_track_pool.gd",
	"res://tests/mesh/test_deck.gd",
	"res://tests/mesh/test_speaker_lag.gd",
	"res://tests/mesh/test_match_taps.gd",
	"res://tests/journal/test_habits.gd",
	"res://tests/q6/test_growth_gates.gd",
	"res://tests/journal/test_corners.gd",
	"res://tests/integration/test_growth_wire.gd",
	"res://tests/integration/test_match_wire.gd",
	"res://tests/voice/test_reply_rate.gd",
	"res://tests/brain/test_brain_bus_smoke.gd",
	"res://tests/brain/test_character_changing_line.gd",
	"res://tests/brain/test_connectome_escape.gd",
	"res://tests/brain/test_connectome_fixture.gd",
	"res://tests/brain/test_connectome_perf.gd",
	"res://tests/brain/test_connectome_plugin_compatibility.gd",
	"res://tests/brain/test_connectome_realpack.gd",
	"res://tests/brain/test_connectome_ring.gd",
	"res://tests/brain/test_connectome_tier.gd",
	"res://tests/brain/test_ffbrain_encode_ref_parity.gd",
	"res://tests/brain/test_ffbrain_full.gd",
	"res://tests/brain/test_fly_brain_smoke.gd",
	"res://tests/brain/test_fly_brain_wiring.gd",
	"res://tests/brain/test_fly_perf.gd",
	"res://tests/brain/test_mb_line_is_pure.gd",
	"res://tests/brain/test_optic_lobe_from_thumbnail.gd",
	"res://tests/brain/test_optic_lobe_smoke.gd",
	"res://tests/brain/test_skill_memory.gd",
	"res://tests/brain/test_skill_memory_circular.gd",
	"res://tests/brain/test_skill_memory_knobs.gd",
	"res://tests/brain/test_skill_memory_reward_gain.gd",
	"res://tests/brain/test_skill_memory_step_plastic.gd",
	"res://tests/brain/test_skill_memory_still_vs_wave.gd",
	"res://tests/integration/test_brain_fed.gd",
	"res://tests/integration/test_config.gd",
	"res://tests/journal/test_bag_replay.gd",
	"res://tests/journal/test_card_actions_receipts.gd",
	"res://tests/journal/test_core_iching_store.gd",
	"res://tests/journal/test_practice_log.gd",
	"res://tests/journal/test_safe_write.gd",
	"res://tests/journal/test_seat_bus.gd",
	"res://tests/mesh/test_acts_smoke.gd",
	"res://tests/mesh/test_broker_smoke.gd",
	"res://tests/mesh/test_chirp_clock.gd",
	"res://tests/mesh/test_core_wmn.gd",
	"res://tests/mesh/test_fabric_smoke.gd",
	"res://tests/mesh/test_mesh_live.gd",
	"res://tests/mesh/test_peer_body_presence.gd",
	"res://tests/mesh/test_relation_live.gd",
	"res://tests/mesh/test_topic_smoke.gd",
	"res://tests/mesh/test_wmn_relation.gd",
	"res://tests/mesh/test_wmn_restart.gd",
	"res://tests/q6/test_cast_bus.gd",
	"res://tests/q6/test_core_iching.gd",
	"res://tests/q6/test_core_pacing.gd",
	"res://tests/q6/test_dtw_ruler_generic_dims.gd",
	"res://tests/q6/test_dyad.gd",
	"res://tests/q6/test_habits_q6.gd",
	"res://tests/q6/test_huohoutu_dual_mandala.gd",
	"res://tests/q6/test_oracle_tendency_smoke.gd",
	"res://tests/q6/test_prior_stillness.gd",
	"res://tests/q6/test_q6_cast_version.gd",
	"res://tests/q6/test_q6_core.gd",
	"res://tests/q6/test_q6_equivariance.gd",
	"res://tests/q6/test_q6_lattice_smoke.gd",
	"res://tests/q6/test_relation.gd",
	"res://tests/q6/test_wedge_trigram_table.gd",
	"res://tests/senses/test_addon_bus.gd",
	"res://tests/senses/test_backend_geometry.gd",
	"res://tests/senses/test_clock_smoke.gd",
	"res://tests/senses/test_consents_smoke.gd",
	"res://tests/senses/test_core_senses.gd",
	"res://tests/senses/test_device_profile.gd",
	"res://tests/senses/test_device_profile_lane.gd",
	"res://tests/senses/test_doors_eye.gd",
	"res://tests/senses/test_gauge_smoke.gd",
	"res://tests/senses/test_geo_smoke.gd",
	"res://tests/senses/test_heading_smoke.gd",
	"res://tests/senses/test_ixbody_adapter_absent.gd",
	"res://tests/senses/test_ixbody_adapter_signals.gd",
	"res://tests/senses/test_ixcap_adapter.gd",
	"res://tests/senses/test_ixloc_adapter.gd",
	"res://tests/senses/test_ixvoice_adapter.gd",
	"res://tests/senses/test_model_store_device.gd",
	"res://tests/senses/test_own_caps.gd",
	"res://tests/senses/test_sense_skill_hop.gd",
	"res://tests/ui/test_gesture_run_a.gd",
	"res://tests/ui/test_gesture_run_b.gd",
	"res://tests/ui/test_gesture_run_c.gd",
	"res://tests/ui/test_gesture_run_d.gd",
	"res://tests/ui/test_gesture_run_e.gd",
	"res://tests/ui/test_gesture_run_f.gd",
	"res://tests/ui/test_gesture_run_g.gd",
	"res://tests/ui/test_gesture_run_h.gd",
	"res://tests/ui/test_style_audit.gd",
	"res://tests/ui/test_disc_bounds.gd",
	"res://tests/ui/test_cube3d.gd",
	"res://tests/ui/test_wake.gd",
	"res://tests/ui/test_ui_tables.gd",
	"res://tests/integration/test_connect_meeting.gd",
	"res://tests/integration/test_silence.gd",
	"res://tests/ui/test_cube_walk.gd",
	"res://tests/integration/test_plugin_int_answers.gd",
	"res://tests/integration/test_boot_first_frame.gd",
	"res://tests/integration/test_pack_stamp.gd",
	"res://tests/voice/test_no_block_streaming.gd",
	"res://tests/mesh/test_meeting_symmetric.gd",
	"res://tests/ui/test_phone_screens.gd",
	"res://tests/integration/test_boot_weight.gd",
	"res://tests/ui/test_arrow_direction.gd",
	"res://tests/ui/test_fx1.gd",
	"res://tests/voice/test_line_guard.gd",
	"res://tests/creature/test_ball_original.gd",
	"res://tests/voice/test_connectome_plugin_compatibility_voice.gd",
	"res://tests/voice/test_core_mnn.gd",
	"res://tests/voice/test_core_qwen.gd",
	"res://tests/voice/test_ffbrain_encode_ref_parity_voice.gd",
	"res://tests/voice/test_fly_brain_smoke_words.gd",
	"res://tests/voice/test_ixmnn_seam_smoke.gd",
	"res://tests/voice/test_model_store.gd",
	"res://tests/voice/test_qwen_cancel_lane.gd",
	"res://tests/voice/test_qwen_cards_smoke.gd",
	"res://tests/voice/test_qwen_inference_backpressure.gd",
	"res://tests/voice/test_thought_drive.gd",
	# (ad2) an add-on installed from a file and from a Hexy near
	"res://tests/integration/test_addon_share.gd",
	# (mc1) the meeting and the chat together
	"res://tests/mesh/test_mesh_chat.gd",
	"res://tests/creature/test_bearing_lean.gd",
	"res://tests/brain/test_fly_memory.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/creature/test_lung.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/creature/test_lung_wire.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/creature/test_mascot.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/integration/test_body_remote.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/integration/test_body_remote_mesh.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/integration/test_gesture_learn.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/integration/test_gesture_reward.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/integration/test_learn_body.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/integration/test_live_layout.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/integration/test_match_births.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/integration/test_remote_gestures.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/logic/lens/test_ar_room.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/port/test_ambient_smoke.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/port/test_body_deck_smoke.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/port/test_body_sense_smoke.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/port/test_kp_live_smoke.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/port/test_live_glass.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/port/test_mocap_smoke.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/port/test_picture_smoke.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/port/test_pose_sense_smoke.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/port/test_pulse_smoke.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/rhythm/test_dragon_mood.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/rhythm/test_rhythm_lines.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/rhythm/test_rhythm_nudge.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/rhythm/test_rhythm_phase.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/ui/test_connect_compat.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/ui/test_connect_graphs.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/ui/test_hexy_on_top.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/ui/test_share_ring.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/ui/test_teach_grid.gd",  # (gd6) own test of this repo, not the frozen source
	"res://tests/creature/test_lung_rd.gd",  # (b173) own test of this repo, not the frozen source
	"res://tests/ui/test_yinyang_layout.gd",  # (b173) own test of this repo, not the frozen source
	"res://tests/ui/test_sky_rings.gd",  # (b175) own test of this repo, not the frozen source
]

var failed: bool = false


func _initialize() -> void:
	_controls()

	var text: String = FileAccess.get_file_as_string(LEDGER)
	var doc: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not (doc is Dictionary and doc.get("entries") is Array):
		check(false, "%s parses to {entries: [...]}" % LEDGER)
		quit(1)
		return
	var entries: Array = doc["entries"]
	var total: int = int(doc.get("frozen_green", -1))
	var parents: Dictionary = {}
	for e: Variant in entries:
		if e is Dictionary and not e.has("split_of"):
			parents[String(e.get("frozen", "?"))] = true
	check(total > 0 and parents.size() == total and _count_parents(entries) == total,
		"ledger holds %d frozen entries for frozen_green %d (+%d split parts)" % [
			_count_parents(entries), total, entries.size() - _count_parents(entries)])

	var counts: Dictionary = {"ported": 0, "deferred": 0, "dropped": 0, "todo": 0}
	var part_counts: Dictionary = {"ported": 0, "deferred": 0, "dropped": 0, "todo": 0}
	var seen: Dictionary = {}
	var claimed: Dictionary = {}
	var bad: int = 0
	for e: Variant in entries:
		var errs: PackedStringArray = _entry_errors(e, func(p: String) -> bool: return FileAccess.file_exists(p))
		var frozen: String = String(e.get("frozen", "?")) if e is Dictionary else "?"
		if e is Dictionary and seen.has(frozen):
			errs.append("duplicate frozen file")
		seen[frozen] = true
		if errs.is_empty() and e.has("split_of"):
			errs.append_array(_part_errors(e, parents))
		if not errs.is_empty():
			bad += 1
			check(false, "%s: %s" % [frozen, ", ".join(errs)])
			continue
		if e.has("split_of"):
			part_counts[e["status"]] += 1
		else:
			counts[e["status"]] += 1
		if e["status"] == "ported":
			claimed["res://" + String(e["here"])] = true
	check(bad == 0, "every ledger entry is well formed (%d bad)" % bad)

	# (lg1) the ledger says the truth about needs_edge: D26 removed it, so no
	# reason may call it ported while the file is absent.
	var edge_claims: int = 0
	for e: Variant in entries:
		if e is Dictionary and String(e.get("reason", "")).contains("needs_edge.gd is ported"):
			edge_claims += 1
	check(edge_claims == 0 or FileAccess.file_exists("res://scripts/logic/voice/needs_edge.gd"),
		"no ledger reason calls needs_edge ported while it is absent (%d)" % edge_claims)

	var files: PackedStringArray = _collect()
	var orphans: PackedStringArray = _orphans(files, claimed)
	check(orphans.is_empty(), "every test here is named by a ported entry (%d collected) %s" % [
		files.size(), str(orphans) if not orphans.is_empty() else ""])

	check(true, "parity: ported %d · deferred %d · dropped %d · todo %d of %d" % [
		counts.ported, counts.deferred, counts.dropped, counts.todo, total])
	check(true, "split parts: ported %d · deferred %d · dropped %d · todo %d" % [
		part_counts.ported, part_counts.deferred, part_counts.dropped, part_counts.todo])
	quit(1 if failed else 0)


func _count_parents(entries: Array) -> int:
	var n: int = 0
	for e: Variant in entries:
		if not (e is Dictionary and e.has("split_of")):
			n += 1
	return n


## Problems with a split part, given the set of non-part frozen names.
func _part_errors(e: Dictionary, parents: Dictionary) -> PackedStringArray:
	var errs: PackedStringArray = PackedStringArray()
	var parent: Variant = e.get("split_of")
	if not (parent is String and parents.has(parent)):
		errs.append("split_of %s names no frozen entry" % parent)
		return errs
	var stem: String = String(parent).trim_suffix(".gd") + "_"
	var frozen: String = String(e.get("frozen", ""))
	if not (frozen.begins_with(stem) and frozen.length() > stem.length() + 3):
		errs.append("a part of %s must be named %s<part>.gd" % [parent, stem])
	return errs


## Problems with one entry; `exists` answers whether a res:// file exists.
func _entry_errors(e: Variant, exists: Callable) -> PackedStringArray:
	var errs: PackedStringArray = PackedStringArray()
	if not e is Dictionary:
		errs.append("not an object")
		return errs
	for k: Variant in e.keys():
		if not KEYS.has(String(k)):
			errs.append("unknown key %s" % k)
	var frozen: Variant = e.get("frozen")
	if not (frozen is String and frozen.begins_with("tests/") and frozen.ends_with(".gd")):
		errs.append("frozen must be \"tests/<x>.gd\"")
	if not (e.get("tech") is String and TECHS.has(e.get("tech"))):
		errs.append("tech %s not in %s" % [e.get("tech"), TECHS])
	var status: Variant = e.get("status")
	if not (status is String and STATUSES.has(status)):
		errs.append("status %s not in %s" % [status, STATUSES])
		return errs
	var reason: Variant = e.get("reason")
	if status == "ported":
		var here: Variant = e.get("here")
		if not (here is String and _is_runner_test("res://" + here)):
			errs.append("ported needs here = a runner-collected test path, got %s" % here)
		elif not exists.call("res://" + here):
			errs.append("here %s does not exist" % here)
	elif e.has("here"):
		errs.append("here only on ported")
	if status == "deferred" or status == "dropped":
		if not (reason is String and not reason.strip_edges().is_empty()):
			errs.append("%s needs a reason" % status)
	elif e.has("reason"):
		errs.append("reason only on deferred/dropped")
	return errs


func _orphans(files: PackedStringArray, claimed: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for f: String in files:
		if not OWN.has(f) and not claimed.has(f):
			out.append(f)
	return out


## Same rule as tools/run_tests.gd: tests/**/test_*.gd and tests/acceptance/*.gd.
func _is_runner_test(path: String) -> bool:
	if not (path.begins_with(TESTS_ROOT + "/") and path.ends_with(".gd")):
		return false
	return path.get_file().begins_with("test_") or path.get_base_dir() == ACCEPTANCE_DIR


func _collect() -> PackedStringArray:
	var found: PackedStringArray = PackedStringArray()
	_walk(TESTS_ROOT, found)
	found.sort()
	return found


func _walk(dir_path: String, found: PackedStringArray) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	for sub: String in dir.get_directories():
		if not sub.begins_with("."):
			_walk(dir_path.path_join(sub), found)
	for file: String in dir.get_files():
		var full: String = dir_path.path_join(file)
		if _is_runner_test(full):
			found.append(full)


func _controls() -> void:
	var yes: Callable = func(_p: String) -> bool: return true
	var no: Callable = func(_p: String) -> bool: return false
	check(_entry_errors({"frozen": "tests/a.gd", "tech": "q6", "status": "todo"}, yes).is_empty(),
		"control: a plain todo entry is well formed")
	check(_entry_errors({"frozen": "tests/a.gd", "tech": "q6", "status": "ported",
		"here": "tests/q6/test_a.gd"}, yes).is_empty(), "control: a ported entry with an existing here is well formed")
	check(not _entry_errors({"frozen": "tests/a.gd", "tech": "q6", "status": "ported",
		"here": "tests/q6/test_a.gd"}, no).is_empty(), "control: ported with a missing here file is caught")
	check(not _entry_errors({"frozen": "tests/a.gd", "tech": "q6", "status": "ported"}, yes).is_empty(),
		"control: ported without here is caught")
	check(not _entry_errors({"frozen": "tests/a.gd", "tech": "q6", "status": "ported",
		"here": "tests/q6/helper.gd"}, yes).is_empty(), "control: here outside the runner's patterns is caught")
	check(not _entry_errors({"frozen": "tests/a.gd", "tech": "q6", "status": "deferred"}, yes).is_empty(),
		"control: deferred without reason is caught")
	check(not _entry_errors({"frozen": "tests/a.gd", "tech": "q6", "status": "dropped", "reason": "  "}, yes).is_empty(),
		"control: dropped with a blank reason is caught")
	check(not _entry_errors({"frozen": "tests/a.gd", "tech": "q6", "status": "done"}, yes).is_empty(),
		"control: an unknown status is caught")
	check(not _entry_errors({"frozen": "a.gd", "tech": "q6", "status": "todo"}, yes).is_empty(),
		"control: a frozen path outside tests/ is caught")
	check(not _entry_errors({"frozen": "tests/a.gd", "tech": "x", "status": "todo"}, yes).is_empty(),
		"control: an unknown tech is caught")
	check(not _entry_errors({"frozen": "tests/a.gd", "tech": "q6", "status": "todo", "note": 1}, yes).is_empty(),
		"control: an unknown key is caught")
	var parents: Dictionary = {"tests/a.gd": true}
	check(_part_errors({"frozen": "tests/a_ui.gd", "tech": "q6", "status": "deferred", "reason": "r",
		"split_of": "tests/a.gd"}, parents).is_empty(), "control: a split part of a known entry is well formed")
	check(not _part_errors({"frozen": "tests/a_ui.gd", "tech": "q6", "status": "deferred", "reason": "r",
		"split_of": "tests/b.gd"}, parents).is_empty(), "control: a split part of an unknown entry is caught")
	check(not _part_errors({"frozen": "tests/b_ui.gd", "tech": "q6", "status": "deferred", "reason": "r",
		"split_of": "tests/a.gd"}, parents).is_empty(), "control: a split part not named after its parent is caught")
	check(_count_parents([{"frozen": "tests/a.gd"}, {"frozen": "tests/a_ui.gd", "split_of": "tests/a.gd"}]) == 1,
		"control: split parts do not count against frozen_green")
	var orphans: PackedStringArray = _orphans(PackedStringArray([
		"res://tests/q6/test_a.gd", "res://tests/q6/test_b.gd", "res://tests/test_ring.gd"]),
		{"res://tests/q6/test_a.gd": true})
	check(orphans == PackedStringArray(["res://tests/q6/test_b.gd"]),
		"control: an unclaimed test file is caught, own guard tests are not")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
