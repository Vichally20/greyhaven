import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../game/grayhaven_game.dart';
import '../game/perf_meter.dart';
import '../game/hud/hud_painter.dart';
import '../game/input/controls.dart';
import '../services/audio_service.dart';
import '../ui/menu/controls_editor.dart';
import '../ui/menu/main_menu.dart';
import '../sim/missions/subway.dart';
import '../ui/overlays/mission_overlays.dart';
import '../ui/overlays/radio_overlay.dart';
import '../ui/overlays/raid_overlays.dart';
import '../ui/overlays/subway_overlays.dart';
import 'session.dart';
import 'theme.dart';

class GrayhavenApp extends StatefulWidget {
  const GrayhavenApp({super.key, required this.session, required this.audio});

  final Session session;
  final AudioService audio;

  @override
  State<GrayhavenApp> createState() => _GrayhavenAppState();
}

class _GrayhavenAppState extends State<GrayhavenApp> with WidgetsBindingObserver {
  final Controls _controls = Controls();
  late final GrayhavenGame _game = GrayhavenGame(session: widget.session, audio: widget.audio, controls: _controls);
  final FocusNode _focus = FocusNode(debugLabel: 'game keys');

  Session get _session => widget.session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controls.onPause = _game.pause;
    _controls.layout = _session.controls.value;
    _session.screen.addListener(_screenChanged);
    _session.controls.addListener(_layoutChanged);
  }

  void _layoutChanged() => _controls.layout = _session.controls.value;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session.screen.removeListener(_screenChanged);
    _session.controls.removeListener(_layoutChanged);
    _focus.dispose();
    widget.audio.dispose();
    super.dispose();
  }

  /// Pause when the app goes to the background (a call, the home button).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _game.pause();
  }

  /// The screen stays awake only while a mission is being played.
  void _screenChanged() {
    final playing = _session.screen.value == Screen.playing || _session.screen.value == Screen.paused;
    WakelockPlus.toggle(enable: playing).ignore();
    if (_session.screen.value == Screen.playing) _focus.requestFocus();
  }

  bool get _hasCombatHud => _session.mission != null;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Grayhaven',
      debugShowCheckedModeBanner: false,
      showPerformanceOverlay: PerfMeter.enabled,
      theme: grayhavenTheme(),
      home: Scaffold(
        body: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: (node, e) => _controls.key(e) ? KeyEventResult.handled : KeyEventResult.ignored,
          child: LayoutBuilder(
            builder: (context, box) {
              _controls.resize(box.biggest);
              return ValueListenableBuilder<Screen>(
                valueListenable: _session.screen,
                builder: (context, screen, _) => Stack(
                  fit: StackFit.expand,
                  children: [
                    Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: _controls.pointerDown,
                      onPointerMove: _controls.pointerMove,
                      onPointerHover: _controls.pointerMove,
                      onPointerUp: _controls.pointerUp,
                      onPointerCancel: _controls.pointerUp,
                      child: GameWidget<GrayhavenGame>(
                        game: _game,
                        loadingBuilder: (_) => const Center(child: CircularProgressIndicator()),
                      ),
                    ),
                    if (screen != Screen.menu && screen != Screen.controls && _hasCombatHud)
                      IgnorePointer(child: CustomPaint(painter: HudPainter(_game))),
                    if (screen == Screen.playing && _hasCombatHud)
                      HudButtons(
                        session: _session,
                        onSwitch: _controls.requestWeapon,
                        onReload: _controls.requestReload,
                        onPause: _game.pause,
                        onBulletin: _session.mission == 'subway' ? _game.showBulletin : null,
                      ),
                    if (screen == Screen.playing)
                      ValueListenableBuilder<SubwayUi?>(
                        valueListenable: _game.subwayUi,
                        builder: (context, ui, _) {
                          final s = _game.sim;
                          if (ui == null || s is! SubwaySim) return const SizedBox.shrink();
                          return SubwayOverlays(sim: s, ui: ui, onChanged: _game.refreshSubwayUi);
                        },
                      ),
                    if (screen == Screen.playing)
                      ValueListenableBuilder<RaidUi?>(
                        valueListenable: _game.raidUi,
                        builder: (context, ui, _) =>
                            ui == null ? const SizedBox.shrink() : RaidOverlays(ui: ui, onAction: _game.raidAction),
                      ),
                    if (screen == Screen.playing)
                      ValueListenableBuilder<RadioUi?>(
                        valueListenable: _game.radioUi,
                        builder: (context, ui, _) => ui == null
                            ? const SizedBox.shrink()
                            : RadioOverlay(
                                session: _session,
                                ui: ui,
                                dial: _game.radioDial,
                                onToggle: _game.toggleRadio,
                                onTune: _game.radioTune,
                                onPick: _game.radioPick,
                              ),
                      ),
                    if (screen == Screen.paused)
                      PausePanel(onResume: _game.resume, onQuit: () => _game.showMenu(MenuPanel.scenes)),
                    if (screen == Screen.ended)
                      EndPanel(
                        stats: _session.lastStats,
                        mission: _session.mission ?? 'standoff',
                        onRestart: _game.restart,
                        onNext: _game.nextMission,
                        onQuit: () => _game.showMenu(),
                      ),
                    if (screen == Screen.menu) MainMenu(session: _session, thumbs: _game.thumbs, onStart: _game.start),
                    if (screen == Screen.controls)
                      ControlsEditor(session: _session, onDone: () => _session.screen.value = Screen.menu),
                    if (PerfMeter.enabled)
                      IgnorePointer(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: ValueListenableBuilder<String>(
                            valueListenable: _game.perf.text,
                            builder: (context, t, _) => Container(
                              color: const Color(0xCC000000),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 12)),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
