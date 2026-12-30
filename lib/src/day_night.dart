import 'package:flutter/material.dart';
import 'profiles_models.dart';

String periodName(int id) => id == 1 ? 'Tag' : 'Nacht';

/// A custom schedule must stay in the full editor, including disabled drafts.
({int day, int night})? dayNightTimes(ReefDailySchedule schedule) {
  final entries = schedule.entries;
  if (entries.length != 2) return null;
  final day = entries.where((e) => e.profileId == 1).firstOrNull;
  final night = entries.where((e) => e.profileId == 2).firstOrNull;
  if (day == null ||
      night == null ||
      day.endMinute != night.startMinute ||
      night.endMinute != day.startMinute ||
      day.startMinute == night.startMinute) {
    return null;
  }
  return (day: day.startMinute, night: night.startMinute);
}

class DayNightPanel extends StatelessWidget {
  final ReefProfileSnapshot data;
  final bool busy;
  final ValueChanged<ReefRotationProfile> edit;
  final VoidCallback editPoints, advanced, advancedSchedule;
  final ValueChanged<ReefDailySchedule> schedule;
  final ValueChanged<ReefRotationProfile> select;
  const DayNightPanel(
      {super.key,
      required this.data,
      required this.busy,
      required this.edit,
      required this.editPoints,
      required this.advanced,
      required this.advancedSchedule,
      required this.schedule,
      required this.select});

  @override
  Widget build(BuildContext context) {
    final plan = data.zonePlan!;
    final times = dayNightTimes(data.schedule);
    final custom = times == null && data.schedule.entries.isNotEmpty;
    final profiles = [data.profile(1)!, data.profile(2)!];
    final ready = profiles.every((p) => p.configured && !p.reviewRequired);
    final active = data.profile(data.activeProfile);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (active != null && active.id > 2)
        Text('Aktiv · ${active.name} (Erweitert)'),
      Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
              leading: const Icon(Icons.route_outlined),
              title: const Text('Punkte & Grenzen'),
              subtitle: Text(
                  '${plan.left}° bis ${plan.right}°\n${plan.count - 1} von 5 Punkten'),
              trailing: const Icon(Icons.chevron_right),
              onTap: busy ? null : editPoints)),
      for (final p in profiles)
        Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
                leading: Icon(p.id == 1
                    ? Icons.wb_sunny_outlined
                    : Icons.nights_stay_outlined),
                title: Text(
                    '${periodName(p.id)}${p.id == data.activeProfile ? " · aktiv" : ""}'),
                subtitle: Text(!p.configured
                    ? 'Profil anlegen'
                    : p.reviewRequired
                        ? '${p.name} · Bitte prüfen'
                        : '${p.name} · ${p.enabledZones.length}/${plan.count} aktiv\n${p.enabledZones.map((i) => p.zones.speeds[i]).join(" / ")} °/s'),
                onTap: busy ? null : () => edit(p),
                trailing: const Icon(Icons.chevron_right))),
      Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
              leading: const Icon(Icons.schedule),
              title: Text(
                  data.schedule.enabled ? 'Zeitplan aktiv' : 'Zeitplan aus'),
              subtitle: Text(custom
                  ? 'Eigener Zeitplan · unter Erweitert bearbeiten'
                  : !ready
                      ? 'Zuerst Tag und Nacht anlegen und prüfen'
                      : times == null
                          ? 'Uhrzeiten festlegen'
                          : 'Tag ab ${formatMinute(times.day)} · Nacht ab ${formatMinute(times.night)}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: busy
                  ? null
                  : custom
                      ? advancedSchedule
                      : !ready
                          ? null
                          : () async {
                              final result =
                                  await showDialog<ReefDailySchedule>(
                                      context: context,
                                      builder: (_) => DayNightTimesDialog(
                                          day: times?.day ?? 480,
                                          night: times?.night ?? 1200));
                              if (context.mounted && result != null) {
                                schedule(result);
                              }
                            })),
      const SizedBox(height: 8),
      Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
        for (final p in profiles)
          if (p.configured && !p.reviewRequired)
            OutlinedButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (data.schedule.enabled) {
                          final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                      title:
                                          const Text('Zeitplan ausschalten?'),
                                      content: Text(
                                          'Dann gilt dauerhaft das Profil ${periodName(p.id)} (${p.name}).'),
                                      actions: [
                                        TextButton(
                                            onPressed: () => Navigator.pop(ctx),
                                            child: const Text('Abbrechen')),
                                        FilledButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            child: const Text('Fest wählen'))
                                      ]));
                          if (ok != true || !context.mounted) return;
                        }
                        select(p);
                      },
                child: Text('${periodName(p.id)} fest wählen'))
      ]),
      TextButton.icon(
          onPressed: busy ? null : advanced,
          icon: const Icon(Icons.tune),
          label: const Text('Erweitert'))
    ]);
  }
}

class DayNightTimesDialog extends StatefulWidget {
  final int day, night;
  const DayNightTimesDialog(
      {super.key, required this.day, required this.night});
  @override
  State<DayNightTimesDialog> createState() => _TimesState();
}

class _TimesState extends State<DayNightTimesDialog> {
  late int day = widget.day, night = widget.night;
  Widget _time(bool isDay) {
    final minute = isDay ? day : night;
    return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(isDay ? 'Tag ab' : 'Nacht ab'),
        trailing: Text(formatMinute(minute),
            style: Theme.of(context).textTheme.titleLarge),
        onTap: () async {
          final t = await showTimePicker(
              context: context,
              initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
              builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(alwaysUse24HourFormat: true),
                  child: child!));
          if (t == null || !mounted) return;
          final value = t.hour * 60 + t.minute;
          setState(() {
            if (isDay) {
              day = value;
            } else {
              night = value;
            }
          });
        });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          scrollable: true,
          title: const Text('Zeitplan'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            _time(true),
            _time(false),
            if (day == night)
              const Text('Bitte zwei verschiedene Uhrzeiten wählen.')
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Abbrechen')),
            FilledButton(
                onPressed: day == night
                    ? null
                    : () => Navigator.pop(
                        context,
                        ReefDailySchedule(enabled: true, entries: [
                          ReefScheduleEntry(
                              startMinute: day, endMinute: night, profileId: 1),
                          ReefScheduleEntry(
                              startMinute: night, endMinute: day, profileId: 2)
                        ])),
                child: const Text('Zeitplan aktivieren'))
          ]);
}
