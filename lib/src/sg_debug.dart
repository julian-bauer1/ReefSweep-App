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

  void _poll() {
    retry?.cancel();
    retry = Timer(const Duration(seconds: 2), () {
      if (mounted && active && ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_request('read'));
      }
    });
  }

  Future<void> _request(String command, {int? automatic, int? manual, int? direction}) async {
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
      final allowed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(start
              ? 'Einmal nach ${direction == -1 ? "links" : "rechts"} fahren?'
              : 'Referenz übernehmen?'),
          content: SingleChildScrollView(child: Text(start
              ? 'Nur für die 325°-Mechanik. Nocke stromlos mittig ausgerichtet, '
                'Anschläge fest und Weg frei? Der Motor fährt sofort mit 250 mA '
                'gegen den Anschlag und zurück. Keine Kontakterkennung. '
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
      await api.assertIdentity(device.host, widget.id);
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
          if (command == 'hardstop') ...{'side':'$direction','centered':'1'},
          if (command == 'hard_confirm') 'checked':'1',
          if (command == 'currents') ...{'auto_ma':'$automatic','manual_ma':'$manual'},
          if (command == 'home' && free) 'free_start':'1',
          if (command == 'home' && !free) 'centered':'1',
          if (command == 'interval') ...{'minutes':'$value','side':'$side','speed':'$speed'},
        });
      if (!mounted || seq != requestId) return;
      if (command == 'currents') {
        if (result['auto_ma'] != automatic || result['manual_ma'] != manual) {
          throw const FormatException('Fahrströme wurden nicht bestätigt.');
        }
        feedback = 'Fahrströme gespeichert.';
      }
      setState(() => data = result);
      if (!active) await widget.refresh();
    } catch (e) {
      if (mounted && seq == requestId) setState(() => issue = 'Status prüfen. $e');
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
      if (data['auto_ma'] is int && data['manual_ma'] is int)
        DriveCurrentPanel(
          key: ValueKey("${widget.id}/${data['auto_ma']}/${data['manual_ma']}"),
          hardstop: hard,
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
  final VoidCallback confirm;

  const HardStopControls({super.key, required this.data, required this.busy,
    required this.start, required this.confirm});

  @override
  Widget build(BuildContext context) {
    final side = data['ref_side'] == 1 ? 'Rechts' : 'Links';
    if (data['travel_deg'] != 325 || data['steps_per_rev'] != 3200) {
      return const Text('Start gesperrt. Erforderlich sind 325° und 3200 Pulse pro Umdrehung.');
    }
    if (data['verify_center'] == true) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('$side · Kontakt und Mitte innerhalb von 60 s nach der Rückfahrt prüfen. Danach schaltet der Motor ab.'),
        FilledButton(onPressed: busy ? null : confirm, child: const Text('Kontakt und Mitte bestätigen')),
      ]);
    }
    if (data['referencing'] == true) return Text('$side · Fahrt beobachten');
    if (data['referenced'] == true) return Text('$side · Mitte bestätigt. Position geschätzt.');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Nur aus der markierten Mitte starten. Seite wählen und im Dialog bestätigen.'),
      for (final side in [-1, 1])
        FilledButton(onPressed: busy ? null : () => start(side),
          child: Text(side == -1 ? 'Zum linken Anschlag' : 'Zum rechten Anschlag')),
    ]);
  }
}
