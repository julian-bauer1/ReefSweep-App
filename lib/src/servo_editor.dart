import 'package:flutter/material.dart';
import 'api.dart';
import 'app_theme.dart';
import 'arc.dart';
import 'models.dart';
import 'servo_model.dart';

class ServoEditor extends StatefulWidget {
  final ReefApi api;
  final ReefDevice device;
  final bool calibration;
  final bool schedule;
  const ServoEditor(
      {super.key,
      required this.api,
      required this.device,
      this.calibration = false,
      this.schedule = false});
  @override
  State<ServoEditor> createState() => _ServoEditorState();
}

class _ServoEditorState extends State<ServoEditor> {
  ServoSnapshot? source;
  late ServoConfig draft;
  int tab = 0;
  bool busy = false;
  String? error;
  bool get dirty => source != null && source!.config.csv != draft.csv;
  void change(Map<int, int> changes) => setState(() {
        draft = draft.edit(changes);
        error = null;
      });

  @override
  void initState() {
    super.initState();
    _load(first: true);
  }

  Future<bool> _confirm(String title, String detail, String yes) async =>
      await showDialog<bool>(
          context: context,
          builder: (ctx) =>
              AlertDialog(title: Text(title), content: Text(detail), actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Abbrechen')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true), child: Text(yes))
              ])) ??
      false;

  Future<void> _load({bool first = false, bool off = false}) async {
    if (busy) return;
    if (dirty &&
        !off &&
        !await _confirm('Entwurf verwerfen?',
            'Die Werte werden vom Servo neu geladen.', 'Neu laden')) {
      return;
    }
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (off) await widget.api.servoAction(widget.device, 'off');
      final fresh = await widget.api.servoState(widget.device);
      if (!mounted) return;
      if (off && dirty && fresh.id != source!.id) {
        throw const ReefApiException(
            'Servo ausgeschaltet. Konfiguration geändert, bitte neu laden.');
      }
      if (!off || !dirty) draft = fresh.config;
      source = fresh;
      if (first) tab = widget.schedule ? 2 : fresh.active;
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save() async {
    if (busy || !dirty) return;
    final issue = draft.validate();
    if (issue != null) {
      setState(() => error = issue);
      return;
    }
    if (widget.calibration &&
        draft[8] == 1 &&
        source!.config[8] == 0 &&
        !await _confirm(
            'Automatik nach Neustart?',
            'Nach dem Einschalten kann die Pumpe selbstständig anlaufen.',
            'Aktivieren')) {
      return;
    }
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final saved = await widget.api.saveServo(widget.device, source!, draft);
      if (!mounted) return;
      source = saved;
      draft = saved.config;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Auf dem Servo gespeichert.')));
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _card(String title, List<Widget> children) => Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
          padding: ReefUi.cardInsets,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            ...children,
          ])));

  Widget _toggle(int index, String title, {bool enabled = true}) =>
      SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          value: draft[index] == 1,
          onChanged: enabled ? (on) => change({index: on ? 1 : 0}) : null);

  Widget _number(int index, String title, String unit, int min, int max,
      {int factor = 1, bool enabled = true}) {
    String fmt(int v) => factor == 1
        ? '$v'
        : (v / factor).toStringAsFixed(1).replaceAll('.', ',');
    return OutlinedButton(
        onPressed: !enabled
            ? null
            : () async {
                final result = await showDialog<int>(
                    context: context,
                    builder: (_) => _NumberDialog(
                        title: title,
                        unit: unit,
                        initial: fmt(draft[index]),
                        factor: factor,
                        min: min,
                        max: max,
                        hint: '${fmt(min)} bis ${fmt(max)} $unit'));
                if (result != null && mounted) change({index: result});
              },
        style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(title, textAlign: TextAlign.center),
          Text('${fmt(draft[index])} $unit',
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        ]));
  }

  Widget _pair(Widget a, Widget b) => Row(children: [
        Expanded(child: a),
        const SizedBox(width: 8),
        Expanded(child: b)
      ]);

  void _addStop(int p, List<int> slots) {
    final edges = [p, ...slots, p + 1];
    var gap = 1, angle = 0;
    for (int j = 1; j < edges.length; j++) {
      final width = draft[edges[j]] - draft[edges[j - 1]];
      if (width > gap) {
        gap = width;
        angle = draft[edges[j - 1]] + width ~/ 2;
      }
    }
    if (gap == 1) {
      setState(() => error = 'Kein freier Winkel. Schwenkbereich vergrößern.');
      return;
    }
    final slot = [p + 8, p + 10, p + 12].firstWhere((i) => draft[i + 1] == 0);
    change({slot: angle, slot + 1: 5});
  }

  List<Widget> _profile() {
    final p = ServoConfig.base(tab);
    final slots = draft.stops(tab);
    final indices = [p, ...slots, p + 1];
    final park = draft[p + 6] == 1;
    return [
      if (tab == 1)
        _card('Nachtbetrieb', [
          _toggle(p + 6, 'Fest parken'),
          if (park) _number(p + 7, 'Parkposition', '°', -90, 90),
        ]),
      _card(park ? 'Fahrt zur Parkposition' : 'Schwenkbereich', [
        if (!park) ...[
          ReefArcEditor(
              zones: draft.zones(tab),
              position: source!.position,
              handles: [for (final i in indices) draft[i].toDouble()],
              onHandleChanged: (i, angle) {
                final lo = i == 0 ? -90 : draft[indices[i - 1]] + 1;
                final hi =
                    i == indices.length - 1 ? 90 : draft[indices[i + 1]] - 1;
                if (lo <= hi) {
                  change({indices[i]: angle.round().clamp(lo, hi).toInt()});
                }
              }),
          const Text(
              'Grenzen und Haltepunkte im Bogen verschieben oder Zahlen antippen.'),
          const SizedBox(height: 12),
          _pair(_number(p, 'Links', '°', -90, 89),
              _number(p + 1, 'Rechts', '°', -89, 90)),
        ],
        const SizedBox(height: 10),
        _pair(_number(p + 2, 'Tempo', '°/s', 2, 300, factor: 10),
            _number(p + 3, 'Beschleunigung', '°/s²', 1, 100)),
        Slider(
            value: draft[p + 2].toDouble(),
            min: 2,
            max: 300,
            divisions: 298,
            label: '${draft[p + 2] / 10} °/s',
            onChanged: (v) => change({p + 2: v.round()})),
      ]),
      if (!park) ...[
        _card('Pausen an den Grenzen', [
          _pair(_number(p + 4, 'Links', 's', 0, 120),
              _number(p + 5, 'Rechts', 's', 0, 120)),
        ]),
        _card('Haltepunkte · ${slots.length}/3', [
          const Text('Auf Hin- und Rückweg. Jeder Halt hat eine eigene Pause.'),
          for (final i in slots) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: _pair(_number(i, 'Winkel', '°', -90, 90),
                      _number(i + 1, 'Pause', 's', 1, 120))),
              IconButton(
                  tooltip: 'Haltepunkt entfernen',
                  onPressed: () => change({i + 1: 0}),
                  icon: const Icon(Icons.delete_outline)),
            ]),
          ],
          if (slots.length < 3)
            TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Haltepunkt hinzufügen'),
                onPressed: () => _addStop(p, slots)),
        ]),
      ],
      if (draft[0] != 0 || draft[3] != tab)
        OutlinedButton(
            onPressed: () => change({0: 0, 3: tab}),
            child: Text(
                '${tab == 0 ? "Tag" : "Nacht"} fest wählen · Zeitplan aus'))
      else
        const Center(child: Text('Als festes Profil gewählt')),
    ];
  }

  Widget _time(int i, String label) => ListTile(
      leading: Icon(i == 1 ? Icons.wb_sunny_outlined : Icons.dark_mode_outlined,
          color: i == 1 ? Colors.amber : Colors.indigoAccent),
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      trailing: Text(servoTime(draft[i]),
          style: Theme.of(context).textTheme.titleLarge),
      onTap: () async {
        final t = await showTimePicker(
            context: context,
            initialTime: TimeOfDay(hour: draft[i] ~/ 60, minute: draft[i] % 60),
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(alwaysUse24HourFormat: true),
                child: child!));
        if (t != null && mounted) change({i: t.hour * 60 + t.minute});
      });

  List<Widget> _plan() {
    final edges = <int>{0, draft[1], draft[2], 1440}.toList()..sort();
    return [
      _card('Tagesplan', [
        _toggle(0, 'Automatisch wechseln'),
        if (draft[0] == 1) ...[
          ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Row(children: [
                for (var i = 1; i < edges.length; i++)
                  Expanded(
                      flex: edges[i] - edges[i - 1],
                      child: Container(
                          height: 18,
                          color: draft.planned(edges[i - 1]) == 0
                              ? Colors.amber
                              : Colors.indigo)),
              ])),
          const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [Text('00:00'), Text('12:00'), Text('24:00')]),
          _time(1, 'Tag ab'),
          _time(2, 'Nacht ab'),
        ],
      ]),
      _card(draft[0] == 1 ? 'Ohne gültige Uhrzeit' : 'Festes Profil', [
        SegmentedButton<int>(segments: const [
          ButtonSegment(value: 0, label: Text('Tag')),
          ButtonSegment(value: 1, label: Text('Nacht'))
        ], selected: {
          draft[3]
        }, onSelectionChanged: (v) => change({3: v.first})),
        const SizedBox(height: 12),
        const Text(
            'Gerätezeit über WLAN · Europe/Berlin. Ein Wechsel beendet weder eine Pause noch den Handbetrieb.'),
      ])
    ];
  }

  List<Widget> _settings() {
    final off = source!.mode == ServoMode.off;
    return [
      _card('PWM-Kalibrierung', [
        const Text(
            '500–2500 µs ab Servo-Firmware 0.2.3 und nur für passende Servos. '
            'Ohne montierte Pumpe zuerst die Mitte, dann die Endlagen vorsichtig prüfen.'),
        if (!off)
          FilledButton.tonalIcon(
              icon: const Icon(Icons.power_settings_new),
              onPressed: () => _load(off: true),
              label: const Text('Servo ausschalten')),
        const SizedBox(height: 12),
        _pair(_number(4, 'Untergrenze', 'µs', ServoConfig.minPulseUs, 1450,
                enabled: off),
            _number(6, 'Obergrenze', 'µs', 1550, ServoConfig.maxPulseUs,
                enabled: off)),
        const SizedBox(height: 8),
        _number(5, 'Mitte', 'µs', 1100, 1900, enabled: off),
        _toggle(7, 'Drehrichtung umkehren', enabled: off),
      ]),
      _card('Betrieb', [
        _toggle(8, 'Automatik nach Neustart'),
        _toggle(9, 'Signal in Pause und Parkposition aus'),
        const Text(
            'Ohne Signal kann sich die Pumpe verdrehen. Beim Fortsetzen kann der Servo zur Sollposition springen.'),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = source;
    final warning = error ?? (snapshot == null ? null : draft.validate());
    return PopScope<Object?>(
        canPop: !dirty && !busy,
        onPopInvokedWithResult: (popped, result) async {
          if (popped || busy || !dirty) return;
          if (await _confirm('Änderungen verwerfen?',
                  'Der Entwurf ist noch nicht gespeichert.', 'Verwerfen') &&
              mounted) {
            if (context.mounted) Navigator.pop(context);
          }
        },
        child: Scaffold(
          appBar: AppBar(
              title: Text(widget.calibration
                  ? 'Servokalibrierung'
                  : 'Profile & Zeitplan'),
              actions: [
                IconButton(
                    onPressed: busy ? null : _load,
                    tooltip: 'Neu laden',
                    icon: const Icon(Icons.refresh)),
              ]),
          body: IgnorePointer(
              ignoring: busy,
              child: ListView(padding: ReefUi.pagePadding, children: [
                if (busy) const LinearProgressIndicator(),
                if (snapshot != null) ...[
                  Text(
                      '${snapshot.profileName} aktiv · ${servoTime(snapshot.minute)} · ${snapshot.pwm == 0 ? "PWM aus" : "${snapshot.pwm} µs"}'),
                  const SizedBox(height: 14),
                  if (widget.calibration)
                    ..._settings()
                  else ...[
                    SegmentedButton<int>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 0, label: Text('Tag')),
                          ButtonSegment(value: 1, label: Text('Nacht')),
                          ButtonSegment(value: 2, label: Text('Zeitplan')),
                        ],
                        selected: {tab},
                        onSelectionChanged: (v) =>
                            setState(() => tab = v.first)),
                    const SizedBox(height: 10),
                    if (tab == 2) ..._plan() else ..._profile(),
                  ]
                ],
              ])),
          bottomNavigationBar: SafeArea(
              child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (warning != null)
                          Text(warning,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                        FilledButton.icon(
                            onPressed:
                                dirty && !busy && draft.validate() == null
                                    ? _save
                                    : null,
                            icon: const Icon(Icons.save_outlined),
                            label: Text(busy
                                ? 'Bitte warten …'
                                : dirty
                                    ? 'Änderungen speichern'
                                    : 'Keine Änderungen')),
                      ]))),
        ));
  }
}

class _NumberDialog extends StatefulWidget {
  final String title, unit, initial, hint;
  final int min, max, factor;
  const _NumberDialog(
      {required this.title,
      required this.unit,
      required this.initial,
      required this.hint,
      required this.min,
      required this.max,
      required this.factor});
  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final controller = TextEditingController(text: widget.initial)
    ..selection =
        TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  String? error;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void apply() {
    final value = double.tryParse(controller.text.trim().replaceAll(',', '.'));
    final scaled = (value ?? double.nan) * widget.factor;
    if (scaled.isFinite && (scaled < widget.min || scaled > widget.max)) {
      setState(() => error = 'Erlaubt: ${widget.hint}');
      return;
    }
    if (!scaled.isFinite ||
        (scaled - scaled.round()).abs() > 1e-6) {
      setState(() => error = widget.factor == 1
          ? 'Ganze Zahl eingeben'
          : 'Maximal eine Nachkommastelle');
      return;
    }
    Navigator.pop(context, scaled.round());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(widget.title),
          content: TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.numberWithOptions(
                  signed: widget.min < 0, decimal: widget.factor != 1),
              decoration: InputDecoration(
                  suffixText: widget.unit,
                  helperText: widget.hint,
                  errorText: error),
              onSubmitted: (_) => apply()),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Abbrechen')),
            FilledButton(onPressed: apply, child: const Text('Übernehmen'))
          ]);
}
