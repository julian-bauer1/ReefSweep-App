import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'api.dart';
import 'app_theme.dart';
import 'models.dart';

class ServoService extends StatefulWidget {
  final ReefApi api;
  final ReefDevice device;
  const ServoService({super.key, required this.api, required this.device});
  @override
  State<ServoService> createState() => _ServoServiceState();
}

class _ServoServiceState extends State<ServoService> {
  final code = TextEditingController(),
      ssid = TextEditingController(),
      password = TextEditingController();
  String info = '', message = '';
  bool busy = false;
  @override
  void initState() {
    super.initState();
    _run(_read);
  }

  @override
  void dispose() {
    code.dispose();
    ssid.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final d = widget.device;
    final details = await widget.api.servoInfo(d);
    final state = await widget.api.servoState(d);
    final wifi = await widget.api.wifiStatus(d.host);
    if (wifi.deviceId != d.id) {
      throw const ReefApiException('Abweichende Geräte-ID');
    }
    info = '$details\n${wifi.ssid} · ${state.label} · ${state.pwm} µs';
  }

  Future<void> _run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await task();
    } catch (e) {
      message = e is ReefApiException
          ? e.message
          : 'Keine Bestätigung. Verbindung und Gerätestatus prüfen.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> _ask(String title, String detail) async =>
      await showDialog<bool>(
          context: context,
          builder: (ctx) =>
              AlertDialog(title: Text(title), content: Text(detail), actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Abbrechen')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Bestätigen'))
              ])) ??
      false;
  Future<void> _wifi() async {
    final name = ssid.text;
    if (!await _ask('Heim-WLAN wechseln?',
        '${widget.device.name} mit „$name“ verbinden? Die aktuelle Verbindung kann abbrechen.')) {
      return;
    }
    if (!mounted) return;
    await widget.api
        .servoWifi(widget.device, code.text.trim(), name, password.text);
    if (!mounted) return;
    password.clear();
    code.clear();
    message =
        'Wechsel angefordert. Handy mit „$name“ verbinden und in der Übersicht erneut nach Geräten suchen.';
  }

  Future<void> _upload() async {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(
          label: 'Firmware',
          extensions: ['bin'],
          mimeTypes: ['application/octet-stream'])
    ]);
    if (file == null || !mounted) return;
    if (!file.name.toLowerCase().endsWith('.bin') ||
        await file.length() > 0x100000) {
      throw const ReefApiException('Servo-BIN bis 1 MiB auswählen.');
    }
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    if (!await _ask('Firmware installieren?',
        '${file.name} · ${bytes.length} Bytes\n${widget.device.id}\n\nNur eine vertrauenswürdige Servo-BIN verwenden. Keine Signaturprüfung. Während des Updates die Versorgung eingeschaltet lassen.')) {
      return;
    }
    if (!mounted) return;
    await widget.api.servoUpdate(widget.device, code.text.trim(), bytes);
    if (!mounted) return;
    code.clear();
    message =
        'Upload bestätigt. Nach dem Neustart Firmware-Version aktualisieren und prüfen.';
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Servo-Service'), actions: [
          IconButton(
              onPressed: busy ? null : () => _run(_read),
              tooltip: 'Aktualisieren',
              icon: const Icon(Icons.refresh))
        ]),
        body: ListView(padding: ReefUi.pagePadding, children: [
          if (busy) const LinearProgressIndicator(),
          SelectableText(info),
          const SizedBox(height: 18),
          const Text(
              'Service-Code aus dem USB-Monitor (115200 Baud). Die Übertragung erfolgt über lokales HTTP. Nur im vertrauenswürdigen Heimnetz verwenden.'),
          const SizedBox(height: 12),
          TextField(
              controller: code,
              enabled: !busy,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Service-Code')),
          const SizedBox(height: 14),
          Card(
              child: ExpansionTile(
                  title: const Text('Heim-WLAN ändern'),
                  leading: const Icon(Icons.wifi),
                  childrenPadding: ReefUi.cardInsets,
                  children: [
                TextField(
                    controller: ssid,
                    enabled: !busy,
                    autocorrect: false,
                    decoration: const InputDecoration(
                        labelText: 'Netzwerkname (2,4 GHz)')),
                const SizedBox(height: 10),
                TextField(
                    controller: password,
                    enabled: !busy,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration:
                        const InputDecoration(labelText: 'WLAN-Passwort')),
                const SizedBox(height: 10),
                FilledButton(
                    onPressed: busy ? null : () => _run(_wifi),
                    child: const Text('Verbinden')),
              ])),
          Card(
              child: ExpansionTile(
                  title: const Text('Firmware aktualisieren'),
                  leading: const Icon(Icons.system_update_alt),
                  childrenPadding: ReefUi.cardInsets,
                  children: [
                const Text(
                    'Servo ausschalten. Bei aktiviertem automatischem Neustart kann der Servo nach dem Update anlaufen. Ausschließlich ReefSweep-Servo für D1 mini verwenden.'),
                const SizedBox(height: 10),
                FilledButton(
                    onPressed: busy ? null : () => _run(_upload),
                    child: const Text('Servo-BIN auswählen')),
              ])),
        ]),
        bottomNavigationBar: message.isEmpty
            ? null
            : SafeArea(
                child:
                    Padding(padding: ReefUi.cardInsets, child: Text(message))),
      ));
}
