import 'dart:async';
import 'package:flutter/material.dart';
import 'app_state.dart';
import 'drive_current.dart';

class SgDebug extends StatefulWidget {
  final ReefAppState app;
  final String id;
  final Map<String,dynamic> initial;
  final Future<void> Function() refresh;
  const SgDebug({super.key, required this.app, required this.id,
    required this.initial, required this.refresh});
  @override
  State<SgDebug> createState() => _SgDebugState();
}

class _SgDebugState extends State<SgDebug> {
  late Map<String,dynamic> data;
  late final TextEditingController minutes, accel, dwell;
  String? feedback;
  late int speed, side;
  Timer? retry;
  bool sending = false;
  String? issue;
  bool get active => data['referencing'] == true;
  bool get hard => data['hardstop'] == true;
  bool get autoPath => data['hard_auto_path'] == true;
  bool get free => data['home_free'] == true;

  @override
  void initState() {
    super.initState();
    data = widget.initial;
    minutes = TextEditingController(text: '${data['reference_minutes'] ?? 60}');
    accel = TextEditingController(text: '${data['accel'] ?? ''}');
    dwell = TextEditingController(text: '${data['dwell'] ?? ''}');
    speed = data['ref_speed'] as int? ?? 5;
    side = data['ref_side'] as int? ?? -1;
    if (active) _poll();
  }
  @override
  void didUpdateWidget(SgDebug oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!sending && !identical(oldWidget.initial, widget.initial)) {
      data = widget.initial;
      if (active) _poll();
    }
  }
  @override
  void dispose() { retry?.cancel(); minutes.dispose(); accel.dispose(); dwell.dispose(); super.dispose(); }

  void _poll({bool checkOnce = false}) {
    retry?.cancel();
    retry = Timer(const Duration(seconds: 2), () {
      if (!mounted || (!active && !checkOnce)) return;
      if (ModalRoute.of(context)?.isCurrent != true) {
        _poll(checkOnce: checkOnce);
      } else {
        unawaited(_request('read'));
      }
    });
  }

  Future<void> _request(String command, {int? automatic, int? manual, int? direction, bool fromEnd = false}) async {
    if (sending && command != 'cancel') return;
    final device = widget.app.devices[widget.id];
    if (device == null) return;
    final value = int.tryParse(minutes.text.trim());
    if (command == 'interval' && (value == null || value < 0 || value > 1440)) {
      setState(() => issue = 'Intervall zwischen 0 und 1440 Minuten eingeben.');
      return;
    }
    if (command == 'hardstop' || command == 'hard_confirm') {
      final start = command == 'hardstop';
      final origin = fromEnd
          ? 'direkt am ${direction == 1 ? "linken" : "rechten"} Anschlag (ganzer Weg, 325°)'
          : 'in der markierten Mitte';
      final allowed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(start
              ? 'Einmal nach ${direction == -1 ? "links" : "rechts"} fahren?'
              : 'Referenz übernehmen?'),
          content: SingleChildScrollView(child: Text(start
              ? autoPath
                ? 'Der Motor fährt mit 250 mA den ganzen Weg und automatisch zur Mitte zurück. '
                  'Keine Kontakterkennung. Bis zu 11 Sekunden am Anschlag möglich. '
                  'Beide Anschläge fest, Weg frei und Abschaltung bereit?'
                : 'Nur für die 325°-Mechanik. Nocke stromlos $origin, '
                'Anschläge fest und Weg frei? Der Motor fährt sofort mit 250 mA '
                'gegen den Anschlag und zur Mitte. Keine Kontakterkennung. '
                'Versorgung zum Abschalten erreichbar halten.'
              : 'Hat die Nocke den gewählten Anschlag berührt und steht sie jetzt '
                'wieder mittig? Nur dann bestätigen. Bei Unsicherheit Motor AUS wählen.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(ctx,true),
              child: Text(start ? 'Jetzt fahren' : 'Ja, Mitte stimmt')),
          ],
        ),
      );
      if (!mounted || allowed != true || !hard || sending) return;
    }
    if (command == 'home' || (command == 'interval' && value != 0)) {
      final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: Text(command == 'home' ? 'Beide Anschläge kalibrieren?' : 'Nachreferenzierung aktivieren?'),
        content: Text(command == 'home'
          ? 'Motor AUS, beide Anschläge montiert, gesamter Weg frei. '
            'Die Nocke sollte vor dem Start mittig stehen. Nur stromlos ausrichten. '
            'Die Achse fährt sofort los. Abschaltung an der Versorgung bereithalten.'
          : 'Im Automatikbetrieb fährt der Motor am gewählten Umkehrpunkt über die Profilgrenze hinaus bis zum Anschlag. Den gesamten Weg freihalten.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx,true),
            child: Text(command == 'home' ? 'Jetzt starten' : 'Übernehmen')),
        ]));
      if (!mounted || ok != true) return;
    }
    if (!mounted) return;
    final seq = ++requestId;
    feedback = null;
    retry?.cancel();
    setState(() { sending = true; issue = null; });
    try {
      final api = widget.app.api;
      // Hardstop /service includes the stable ID. A read needs only one GET.
      // An emergency OFF carries device_id, which the hardstop firmware
      // validates before acting. Avoid an independent GET before stopping.
      if (!hard || (command != 'read' && command != 'cancel')) {
        await api.assertIdentity(device.host, widget.id);
      }
      if (!mounted || seq != requestId || device.host != widget.app.devices[widget.id]?.host) return;
      if (command == 'applyMotion' || command == 'saveMotion') {
        final a = double.tryParse(accel.text.replaceAll(',', '.'));
        final ms = int.tryParse(dwell.text);
        if (a == null || !a.isFinite || a < 1 || a > 1000 || ms == null || ms < 0 || ms > 120000) {
          throw const FormatException('Beschleunigung 1–1000 und Pause 0–120000 ms eingeben.');
        }
        await api.post(device.host, 'config', {'accel':'$a','dwell':'$ms'});
        if (command == 'saveMotion') {
          await api.save(device.host);
          feedback = 'Speicherung angefordert.';
        } else {
          feedback = 'Live übernommen.';
        }
        command = 'read';
      }
      final result = command == 'read' ? await api.service(device.host)
        : await api.serviceCommand(device.host, command, {
          'device_id':widget.id,
          if (command == 'hardstop') ...{
            'side':'$direction',
            if (autoPath) 'full':'1'
            else if (fromEnd) 'origin':'${-direction!}' else 'centered':'1',
          },
          if (command == 'hard_confirm') 'checked':'1',
          if (command == 'currents') ...{
            'auto_ma':'$automatic','manual_ma':'$manual',
            if (automatic! > 400 || manual! > 400) 'high_ok':'1',
          },
          if (command == 'home' && free) 'free_start':'1',
          if (command == 'home' && !free) 'centered':'1',
          if (command == 'interval') ...{'minutes':'$value','side':'$side','speed':'$speed'},
        });
      if (!mounted || seq != requestId) return;
      if ((hard || result['hardstop'] == true) && result['device_id'] != widget.id) {
        throw const FormatException('Geräte-ID stimmt nicht. Status verworfen.');
      }
      if (command == 'currents') {
        if (result['auto_ma'] != automatic || result['manual_ma'] != manual) {
          throw const FormatException('Fahrströme wurden nicht bestätigt.');
        }
        feedback = 'Fahrströme gespeichert.';
      }
      setState(() => data = result);
      if (!active) await widget.refresh();
    } catch (e) {
      if (mounted && seq == requestId) {
        setState(() => issue = command == 'read'
            ? 'Status nicht aktuell. $e'
            : 'Befehl nicht bestätigt. Status prüfen. $e');
        if (hard && !active && command != 'read') _poll(checkOnce: true);
      }
    } finally {
      if (mounted && seq == requestId) {
        setState(() => sending = false);
        if (active) _poll();
      }
    }
  }
  int requestId = 0;

  @override
  Widget build(BuildContext context) => Card(child: Padding(
    padding: const EdgeInsets.all(14),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(hard ? 'Einmalige Anschlagfahrt' : 'Debug · SG115', style: Theme.of(context).textTheme.titleLarge),
      Text('${data['driver_state']} · ${data['referenced']==true ? "referenziert" : "Position unbekannt"}'),
      if (hard)
        const Text('325° · 250 mA · 30°/s · ohne StallGuard. Keine automatische Nachreferenzierung.')
      else Text('Weg ${data['span']} · gespeichert ${data['saved_span']} Pulse'),
      if (feedback != null) Text(feedback!),
      if (issue != null) Text(issue!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (hard)
        HardStopControls(
          data: data, busy: sending,
          start: (v) => _request('hardstop', direction: v),
          across: (v) => _request('hardstop', direction: v, fromEnd: true),
          confirm: () => _request('hard_confirm'),
        )
      else FilledButton(onPressed: sending || active || data['referenced']==true ? null : () => _request('home'),
        child: const Text('Beide Anschläge kalibrieren')),
      OutlinedButton(onPressed: () => _request('cancel'), child: const Text('Abbrechen / Motor AUS')),
      TextButton(onPressed: sending ? null : () => _request('read'), child: const Text('Status lesen')),
      const Text('HTTP kann während schneller Fahrten verzögert sein. Motor AUS löscht die Referenz.'),
      if (data['last_fault'] case final Map<String, dynamic> fault) ...[
        const Divider(),
        SelectableText(formatLastFault(fault)),
        const Text('Bleibt bis zum nächsten Fehler oder Neustart abrufbar.'),
      ],
      if (data['diagnostics'] is Map)
        BootDiagnostics(data['diagnostics'] as Map),
      if (data['auto_ma'] is int && data['manual_ma'] is int)
        DriveCurrentPanel(
          key: ValueKey("${widget.id}/${data['auto_ma']}/${data['manual_ma']}"),
          hardstop: hard,
          maxMa: data['max_drive_ma'] == 800 ? 800 : 400,
          automatic: data['auto_ma'] as int,
          manual: data['manual_ma'] as int,
          editable: !active && data['current_editable'] == true,
          busy: sending,
          onSave: (a, m) => _request('currents', automatic: a, manual: m),
        ),
      if (free) ...[
        const Divider(),
        Text('Mechanik ${data['travel_deg']}° · Arbeitsbereich ±${data['limit_deg']}°'),
        Text('Aktiv bis Neustart · ${data['reference_minutes']} min · ${data['ref_side']==1?"rechts":"links"} · max. ${data['ref_speed']} °/s'),
        if (data['referenced']==true && data['reference_minutes']!=0 && !active)
          Text('Fällig in ${data['due_s']} s beim letzten Abruf'),
        const Text('Nach Neustart gilt die Firmware-Vorgabe. Die Fahrt verlässt den Profilbereich.'),
        const SizedBox(height: 12),
        TextField(controller: minutes, keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Minuten · 0 = aus')),
        DropdownButtonFormField<int>(initialValue: side,
          decoration: const InputDecoration(labelText: 'Anschlag'),
          items: const [DropdownMenuItem(value:-1,child:Text('Links')),DropdownMenuItem(value:1,child:Text('Rechts'))],
          onChanged: (v) { if(v!=null) side=v; }),
        DropdownButtonFormField<int>(initialValue: speed,
          decoration: const InputDecoration(labelText: 'Annäherung und Rückweg'),
          items: List.generate(10,(i)=>DropdownMenuItem(value:i+1,child:Text('Max. ${i+1} °/s'))),
          onChanged: (v) { if(v!=null) speed=v; }),
        OutlinedButton(onPressed: sending || active ? null : () => _request('interval'),
          child: const Text('Bis Neustart übernehmen')),
      ],
      if (free || hard) ...[
        const Divider(),
        TextField(controller:accel,keyboardType:const TextInputType.numberWithOptions(decimal:true),
          decoration:const InputDecoration(labelText:'Beschleunigung (°/s²)')),
        TextField(controller:dwell,keyboardType:TextInputType.number,
          decoration:const InputDecoration(labelText:'Endlagenpause (ms)')),
        TextButton(onPressed:sending || active ? null : ()=>_request('applyMotion'),
          child:const Text('Bewegungswerte live übernehmen')),
        TextButton(onPressed:sending || active ? null : ()=>_request('saveMotion'),
          child:const Text('Bewegungswerte übernehmen und speichern')),
        Text(data['save_pending']==true?'Speicherung ausstehend':'Kein ausstehender Schreibvorgang'),
      ],
      const Divider(),
      if (data['uart_poll'] == false)
        const Text('UART · Letzte Prüfung. Keine laufende Treiberabfrage. Ein Reset kann bis zum nächsten Zugriff unbemerkt bleiben.'),
      SelectableText('Letzter Motorstopp ${data['last_stop'] ?? "–"}\n'
        'UART ${data['uart_ok']} · fehlerhaft ${data['uart_bad']} · Timeouts ${data['uart_timeouts']}\n'
        'DRV ${data['drv']} · GSTAT ${data['gstat']} · SG ${hard ? 'aus' : data['sg_result']}\n'
        'Schritte (geschätzt/Ziel) ${data['steps']} / ${data['target_steps']}\n'
        'Restabweichung ${data['residual']} · frühe IRQ ${data['early']}'),
    ])));
}

class HardStopControls extends StatelessWidget {
  final Map<String,dynamic> data;
  final bool busy;
  final ValueChanged<int> start;
  final ValueChanged<int>? across;
  final VoidCallback confirm;

  const HardStopControls({super.key, required this.data, required this.busy,
    required this.start, this.across, required this.confirm});

  @override
  Widget build(BuildContext context) {
    final side = data['ref_side'] == 1 ? 'Rechts' : 'Links';
    if (data['travel_deg'] != 325 || data['steps_per_rev'] != 3200) {
      return const Text('Start gesperrt. Erforderlich sind 325° und 3200 Pulse pro Umdrehung.');
    }
    if (data['verify_center'] == true) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('$side · Kontakt und Mitte innerhalb von 60 s nach der Rückfahrt prüfen. Danach schaltet der Motor ab.'),
        FilledButton(onPressed: busy ? null : confirm, child: const Text('Mitte bestätigen')),
      ]);
    }
    final full = data['hard_auto_path'] == true;
    if (data['referencing'] == true) {
      if (data['driver_state'] == 'HARD_CENTER') {
        return const Text('Automatische Rückfahrt zur Mitte');
      }
      return Text(full ? '$side · Voller Weg, danach automatisch zur Mitte' : '$side · Fahrt beobachten');
    }
    if (data['referenced'] == true) return Text('$side · Mitte bestätigt. Position geschätzt.');
    if (full) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Voller Weg aus jeder Startposition. Fahrt beobachten.'),
        for (final side in [-1, 1])
          FilledButton(onPressed: busy ? null : () => start(side),
            child: Text(side == -1 ? 'Links referenzieren' : 'Rechts referenzieren')),
      ]);
    }
    // Older firmware still needs an explicit start position.
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Start aus der markierten Mitte'),
      for (final side in [-1, 1])
        FilledButton(onPressed: busy ? null : () => start(side),
          child: Text(side == -1 ? 'Zum linken Anschlag' : 'Zum rechten Anschlag')),
      if (data['hard_full'] == true && across != null) ...[
        const SizedBox(height: 12),
        const Text('Start direkt am Anschlag · voller Weg und zurück zur Mitte'),
        for (final target in [1, -1])
          OutlinedButton(onPressed: busy ? null : () => across!(target),
            child: Text(target == 1 ? 'Von links nach rechts' : 'Von rechts nach links')),
      ],
    ]);
  }
}

class BootDiagnostics extends StatelessWidget {
  final Map data;
  const BootDiagnostics(this.data, {super.key});

  String _date(dynamic epoch) {
    if (epoch is! int || epoch <= 0 || epoch > 4294967295) return 'Uhrzeit unbekannt';
    final value = DateTime.fromMillisecondsSinceEpoch(epoch * 1000).toLocal();
    return value.toString().split('.').first;
  }

  String _duration(dynamic ms) {
    if (ms is! int || ms < 0) return 'unbekannt';
    return Duration(milliseconds: ms).toString().split('.').first;
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final rtc = d['source'] == 'RTC';
    final flash = d['source'] == 'FLASH';
    final fault = (d['fault_boot'] ?? 0) != 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Divider(),
      Text('Neustarts & Fehler', style: Theme.of(context).textTheme.titleMedium),
      Text("Start Nr. ${d['boot']} · ${d['reset']}"),
      Text("Start in Handyzeit · ${_date(d['boot_epoch'])}"),
      if (d['pc'] is int && d['pc'] != 0)
        Text("Exception ${d['exception']} · PC 0x${(d['pc'] as int).toRadixString(16)}"),
      Text("Laufzeit ${_duration(d['ms'])} · Heap-Minimum ${d['min_heap']} Byte"),
      Text(d['flash'] != 1
          ? 'Flash nicht verfügbar. Startnummer und Historie sind nicht gesichert.'
          : d['pending'] == 1
              ? 'Speicherung ausstehend · erst bei Motor AUS'
              : 'Flash gespeichert'),
      if (d['rtc'] != 1) const Text('RTC-Speicher nicht verfügbar'),
      if (rtc || flash) ...[
        const SizedBox(height: 8),
        Text(rtc ? 'Vor dem Neustart · letzte RTC-Probe'
            : 'Früherer Flash-Stand · letzter Modus vor Reset unbekannt'),
        Text("${d['prev_mode']} · ${d['prev_state']} · ${d['prev_armed'] == 1 ? 'freigegeben' : 'gesperrt'}"),
        Text("Nach ${_duration(d['prev_ms'])} · Heap-Minimum ${d['prev_heap']} Byte"),
        Text("Schritte geschätzt ${d['prev_steps']} · Ziel ${d['prev_target']}"),
      ] else
        const Text('Kein vorheriger Start gespeichert'),
      const SizedBox(height: 8),
      if (fault) ...[
        Text("Letzter Fehler · Start Nr. ${d['fault_boot']}"),
        Text("${d['cause']} · ${d['phase']}"),
        Text("${_date(d['fault_epoch'])} · nach ${_duration(d['fault_ms'])}"),
        Text("Schritte ${d['position']} · Ziel ${d['target']} · ${d['ma']} mA"),
        Text("Trip ${d['trip']} · Register ${d['reg']} · TX ${d['tx_us']} µs"),
      ] else
        const Text('Kein Motorfehler gespeichert'),
    ]);
  }
}
