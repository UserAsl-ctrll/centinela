import 'package:material_ui/material_ui.dart';

import '../core/events.dart';
import '../core/module_host.dart';
import 'mesh_view.dart';
import 'radar_view.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.host});
  final ModuleHost host;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    // Tras el primer frame, para que los diálogos de permisos puedan mostrarse.
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.host.startAll());
  }

  @override
  void dispose() {
    widget.host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Centinela'),
        actions: [
          ValueListenableBuilder(
            valueListenable: host.energyMode,
            builder: (_, mode, _) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SegmentedButton<EnergyMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: EnergyMode.patrol, label: Text('Patrulla')),
                  ButtonSegment(value: EnergyMode.saver, label: Text('Ahorro')),
                ],
                selected: {mode},
                onSelectionChanged: (s) => host.setEnergyMode(s.first),
              ),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: host.blackboard,
        builder: (context, _) => switch (_tab) {
          0 => _Dashboard(host: host),
          1 => RadarView(board: host.blackboard),
          2 => MeshView(board: host.blackboard, bus: host.bus),
          _ => _ModulesList(host: host),
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Panel'),
          NavigationDestination(icon: Icon(Icons.radar), label: 'Radar'),
          NavigationDestination(icon: Icon(Icons.forum_outlined), label: 'Grupo'),
          NavigationDestination(icon: Icon(Icons.extension_outlined), label: 'Módulos'),
        ],
      ),
    );
  }
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({required this.host});
  final ModuleHost host;

  @override
  Widget build(BuildContext context) {
    final b = host.blackboard;
    final trend = b.latest<PressureTrend>();
    final sample = b.latest<PressureSample>();
    final battery = b.latest<BatteryStatus>();
    final forecast = b.latest<BatteryForecast>();
    final nearby = {for (final p in b.recent<ProximityDetected>(since: const Duration(seconds: 30))) p.key}.length;
    final alerts = b.recent<Alert>();

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            _Stat(
              icon: Icons.speed,
              label: 'Presión',
              value: sample == null ? '—' : '${sample.hPa.toStringAsFixed(1)} hPa',
              detail: trend == null
                  ? 'Calculando tendencia (30 min)'
                  : '${trend.changePer3h >= 0 ? '+' : ''}${trend.changePer3h.toStringAsFixed(1)} hPa/3h',
            ),
            _Stat(
              icon: Icons.battery_std,
              label: 'Batería',
              value: battery == null ? '—' : '${battery.level} %',
              detail: battery?.charging == true
                  ? 'Cargando'
                  : forecast?.minutesToEmpty == null
                  ? 'Midiendo consumo'
                  : '~${_hm(forecast!.minutesToEmpty!)} restantes',
            ),
            _Stat(icon: Icons.radar, label: 'Cerca', value: '$nearby', detail: 'dispositivos (30 s)'),
          ],
        ),
        const SizedBox(height: 16),
        Text('Alertas', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (alerts.isEmpty)
          const Card(
            child: ListTile(leading: Icon(Icons.check_circle_outline), title: Text('Sin alertas')),
          ),
        for (final a in alerts)
          Card(
            child: ListTile(
              leading: Icon(_alertIcon(a.level), color: _alertColor(context, a.level)),
              title: Text(a.title),
              subtitle: Text('${a.body}\n${_time(a.at)} · confianza ${(a.confidence * 100).round()} %'),
              isThreeLine: true,
            ),
          ),
      ],
    );
  }

  static String _hm(int minutes) => minutes >= 60 ? '${minutes ~/ 60} h ${minutes % 60} min' : '$minutes min';
  static String _time(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static IconData _alertIcon(AlertLevel l) => switch (l) {
    AlertLevel.info => Icons.info_outline,
    AlertLevel.warning => Icons.warning_amber,
    AlertLevel.critical => Icons.report,
  };

  static Color _alertColor(BuildContext c, AlertLevel l) => switch (l) {
    AlertLevel.info => Theme.of(c).colorScheme.primary,
    AlertLevel.warning => Colors.amber,
    AlertLevel.critical => Theme.of(c).colorScheme.error,
  };
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label, required this.value, required this.detail});
  final IconData icon;
  final String label;
  final String value;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16),
                  const SizedBox(width: 4),
                  Text(label, style: t.labelMedium),
                ],
              ),
              const SizedBox(height: 6),
              Text(value, style: t.titleLarge),
              Text(detail, style: t.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModulesList extends StatelessWidget {
  const _ModulesList({required this.host});
  final ModuleHost host;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: host.status,
      builder: (context, status, _) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final m in host.modules)
            Card(
              child: ListTile(
                leading: Icon(switch (status[m.id]?.state) {
                  ModuleState.running => Icons.check_circle,
                  ModuleState.unavailable => Icons.block,
                  ModuleState.error => Icons.error,
                  _ => Icons.hourglass_empty,
                }),
                title: Text(m.name),
                subtitle: Text(
                  [
                    m.description,
                    'Consumo: ${m.energyCost.name}',
                    if (status[m.id]?.message != null) status[m.id]!.message!,
                  ].join('\n'),
                ),
                isThreeLine: true,
              ),
            ),
        ],
      ),
    );
  }
}
