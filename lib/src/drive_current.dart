import 'package:flutter/material.dart';

class DriveCurrentPanel extends StatefulWidget {
  final int automatic;
  final int manual;
  final bool editable;
  final bool busy;
  final bool hardstop;
  final int maxMa;
  final Future<void> Function(int, int) onSave;

  const DriveCurrentPanel({
    super.key,
    required this.automatic,
    required this.manual,
    required this.editable,
    required this.busy,
    this.hardstop = false,
    this.maxMa = 400,
    required this.onSave,
  });

  @override
  State<DriveCurrentPanel> createState() => _DriveCurrentPanelState();
}

class _DriveCurrentPanelState extends State<DriveCurrentPanel> {
  late int automatic = widget.automatic;
  late int manual = widget.manual;
  bool get enabled => widget.editable && !widget.busy;

  Future<void> save() async {
    final a = automatic;
    final m = manual;
    if (a > widget.automatic || m > widget.manual) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Fahrstrom erhöhen?'),
          content: SingleChildScrollView(child: Text(
            'Automatik $a mA · Manuell $m mA\n\n'
            '${a > 400 || m > 400 ? "800 mA RMS entsprechen ca. 1,13 A Spitze. Eine Angabe von 0,8 A allein reicht dafür nicht aus. Nur mit bestätigter RMS-Freigabe erhöhen.\n\n" : ""}'
            'Nur bei bestätigten R110-Messwiderständen und für den Motor '
            'zulässigem Strom erhöhen. Motor und Treiber können heißer werden. '
            'Kühlung und Temperatur im beaufsichtigten Test prüfen.',
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Werte speichern')),
          ],
        ),
      );
      if (!mounted || !enabled || confirm != true) return;
    }
    await widget.onSave(a, m);
  }

  Widget selector(String label, int value, ValueChanged<int> update) =>
      DropdownButtonFormField<int>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (int ma = 250; ma <= widget.maxMa; ma += 50)
            DropdownMenuItem(value: ma, child: Text('$ma mA')),
        ],
        onChanged: enabled ? (v) {
          if (v != null) setState(() => update(v));
        } : null,
      );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Divider(),
      Text('Fahrstrom', style: Theme.of(context).textTheme.titleMedium),
      if (widget.hardstop)
        const Text('Sollwerte in mA RMS für R110. Anschlagfahrt und Haltestrom bleiben bei 250 mA.')
      else const Text('Sollwerte in mA RMS für R110. Kalibrierung, Nachreferenzierung und Haltestrom bleiben bei 250 mA.'),
      selector('Automatik', automatic, (v) => automatic = v),
      selector('Manuell', manual, (v) => manual = v),
      const SizedBox(height: 8),
      Text('Gespeichert · Automatik ${widget.automatic} mA · Manuell ${widget.manual} mA'),
      if (!widget.editable) const Text('Zum Ändern den Motor stoppen und „Status lesen“ drücken.'),
      OutlinedButton(
        onPressed: enabled && (automatic != widget.automatic || manual != widget.manual) ? save : null,
        child: const Text('Fahrströme speichern'),
      ),
    ],
  );
}

String formatLastFault(Map<String, dynamic> f) {
  final when = Duration(milliseconds: f['ms'] as int);
  final time = when.toString().split('.').first;
  final ref = f['type'] != 'DRIVE';
  final hint = switch (f['trip']) {
    4 => 'Mehr als 40 Pulse ohne aktuellen StallGuard-Wert.',
    5 => 'Suchweg ausgeschöpft. Kein gültiger Anschlag erkannt.',
    _ => f['cause'] == 'CURRENT_SWITCH_FAILED' ? 'Stromumschaltung fehlgeschlagen.' : '',
  };
  final detail = switch (f['detail']) {
    1 => 'UART-Zeitbudget überschritten.',
    2 => 'UART-Daten oder Senden fehlerhaft.',
    3 => 'UART-Antwort unvollständig.',
    4 => 'UART-Synchronisation fehlt.',
    5 => 'Mehrere UART-Zugriffe in Folge instabil.',
    6 => 'Treiber meldet einen Fehler.',
    8 => 'Zu viele UART-Restdaten.',
    9 => 'UART-Sendung unvollständig.',
    10 => 'UART-Prüfsumme falsch.',
    11 => 'UART-Sendezeit überschritten.',
    _ => '',
  };
  return [
    'Letzter Abbruch · $time nach Neustart',
    '${f['type']}${ref ? " · Lauf ${f['run']}" : ""} · ${f['phase']}',
    '${f['cause']} · Trip ${f['trip']}',
    if (hint.isNotEmpty) hint,
    if (detail.isNotEmpty) detail,
    if (f['failed_tx_us'] is int && f['failed_tx_us'] > 0)
      'Register ${f['err_reg']} · längste Sendezeit im Fehlzugriff ${f['failed_tx_us']} µs',
    if (ref) '${f['pulses']} Pulse · ${f['sg_n']} gültige SG-Werte',
    if (f['sg_n'] > 0) 'SG min. ${f['min_sg']} · zuletzt ${f['last_sg']} · Lücke ${f['gap_steps']} Pulse',
    'UART ${ref ? "im Lauf" : "seit Konfiguration"} · ${f['timeout']} Timeouts · ${f['failed']} fehlgeschlagen',
    'Letzter bestätigter Fahrstrom-Sollwert ${f['irun_ma']} mA',
  ].join('\n');
}
