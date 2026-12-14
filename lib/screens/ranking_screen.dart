import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../components/ui/app_panel.dart';
import '../components/ui/app_state_message.dart';
import '../models/body_profile.dart';
import '../models/machine_catalog_item.dart';
import '../models/machine_catalog_view.dart';
import '../models/machine_configuration.dart';
import '../models/ranking.dart';
import '../services/body_profile_service.dart';
import '../services/machine_catalog_service.dart';
import '../services/ranking_service.dart';
import 'profile_screen.dart';

/// Ranking with three tabs (Carga, 1RM, Relativa). Each category shows the
/// machine most people did, one row per person.
class RankingScreen extends StatefulWidget {
  const RankingScreen({super.key});

  @override
  State<RankingScreen> createState() => _RankingScreenState();
}

class _RankingScreenState extends State<RankingScreen> {
  final RankingService _ranking = RankingService();
  final MachineCatalogService _catalog = MachineCatalogService();
  late final Stream<List<RankingEntry>> _entries = _ranking.watchEntries();
  late final Stream<List<MachineCatalogItem>> _items = _catalog.watchCatalog();
  late final Stream<Set<String>> _hidden = _ranking.watchHiddenUids();
  final String? _uid = FirebaseAuth.instance.currentUser?.uid;
  late final Stream<List<BodyWeightEntry>> _weights = _uid == null
      ? const Stream.empty()
      : BodyProfileService().watchWeights(_uid);

  /// Machine picked per category; shared by the three tabs.
  final Map<String, String> _chosen = {};

  void _openProfile() {
    final uid = _uid;
    if (uid == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ProfileScreen(uid: uid)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: RankingMetric.values.length,
      child: Column(
        children: [
          TabBar(
            tabs: [
              for (final metric in RankingMetric.values)
                Tab(text: metric.label),
            ],
          ),
          Expanded(
            child: StreamBuilder<List<RankingEntry>>(
              stream: _entries,
              builder: (context, entriesSnap) {
                return StreamBuilder<List<MachineCatalogItem>>(
                  stream: _items,
                  builder: (context, itemsSnap) {
                    return StreamBuilder<Set<String>>(
                      stream: _hidden,
                      initialData: const {},
                      builder: (context, hiddenSnap) {
                        if (entriesSnap.hasError || itemsSnap.hasError) {
                          return AppStateMessage.error(
                              'Erro ao carregar o ranking.');
                        }
                        if (!entriesSnap.hasData || !itemsSnap.hasData) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }
                        final catalog = indexMachineCatalog(itemsSnap.data!);
                        return StreamBuilder<List<BodyWeightEntry>>(
                          stream: _weights,
                          builder: (context, weightsSnap) => TabBarView(
                            children: [
                              for (final metric in RankingMetric.values)
                                RankingMetricView(
                                  boards: buildRankingBoards(
                                    entries: entriesSnap.data!,
                                    catalogById: catalog,
                                    metric: metric,
                                    hiddenUids: hiddenSnap.data ?? const {},
                                    chosen: _chosen,
                                  ),
                                  metric: metric,
                                  currentUid: _uid,
                                  // Unknown while loading: no prompt yet.
                                  onRegisterWeight:
                                      weightsSnap.data?.isEmpty ?? false
                                          ? _openProfile
                                          : null,
                                  onChoose: (category, machineId) => setState(
                                      () => _chosen[category] = machineId),
                                ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class RankingMetricView extends StatelessWidget {
  const RankingMetricView({
    super.key,
    required this.boards,
    required this.metric,
    required this.onChoose,
    this.currentUid,
    this.onRegisterWeight,
  });

  final List<RankingBoard> boards;
  final RankingMetric metric;

  /// Highlights this person's rows.
  final String? currentUid;
  final void Function(String category, String machineId) onChoose;

  /// Set when this person has no weighing yet, without which they never show
  /// up in the Relativa tab.
  final VoidCallback? onRegisterWeight;

  @override
  Widget build(BuildContext context) {
    final registerWeight =
        metric == RankingMetric.relativa ? onRegisterWeight : null;
    if (boards.isEmpty && registerWeight == null) {
      return const AppStateMessage.empty(
          'Sem marcas ainda. Os treinos concluídos entram aqui.');
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(_explanation(metric),
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        if (registerWeight != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _WeightPrompt(onRegister: registerWeight),
          ),
        for (final board in boards)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _BoardPanel(
              board: board,
              metric: metric,
              currentUid: currentUid,
              onChoose: (id) => onChoose(board.category, id),
            ),
          ),
      ],
    );
  }

  static String _explanation(RankingMetric metric) => switch (metric) {
        RankingMetric.carga =>
          'Maior carga numa série (carga por lado conta os dois lados).',
        RankingMetric.rm1 =>
          'Carga máxima estimada para 1 repetição (fórmula de Epley).',
        RankingMetric.relativa =>
          'Maior carga dividida pelo peso do corpo na data do treino.',
      };
}

class _BoardPanel extends StatelessWidget {
  const _BoardPanel({
    required this.board,
    required this.metric,
    required this.onChoose,
    this.currentUid,
  });

  final RankingBoard board;
  final RankingMetric metric;
  final ValueChanged<String> onChoose;
  final String? currentUid;

  @override
  Widget build(BuildContext context) {
    final me = currentUid;
    return AppPanel(
      title: MachineCatalogCategory.display(board.category).toUpperCase(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButton<String>(
            isExpanded: true,
            value: board.machineId,
            underline: const SizedBox.shrink(),
            items: [
              for (final option in board.machines)
                DropdownMenuItem(
                  value: option.machineId,
                  child: Text(
                    '${option.name} (${option.people} '
                    '${option.people == 1 ? 'pessoa' : 'pessoas'})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: board.machines.length < 2
                ? null
                : (id) {
                    if (id != null) onChoose(id);
                  },
          ),
          const SizedBox(height: 4),
          for (final row in board.rows)
            _RankingRowTile(row: row, metric: metric, isMe: row.uid == me),
        ],
      ),
    );
  }
}

class _RankingRowTile extends StatelessWidget {
  const _RankingRowTile({
    required this.row,
    required this.metric,
    required this.isMe,
  });

  final RankingRow row;
  final RankingMetric metric;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strong = theme.textTheme.titleMedium?.copyWith(
      fontWeight: isMe ? FontWeight.w900 : FontWeight.w600,
      color: isMe ? theme.colorScheme.primary : null,
    );
    final mark = row.mark;
    final date =
        mark.at == null ? '' : ' · ${DateFormat('dd/MM/yy').format(mark.at!)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text('${row.position}º', style: strong),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(isMe ? '${row.name} (você)' : row.name,
                    style: strong, overflow: TextOverflow.ellipsis),
                Text(
                  '${formatKg(mark.loadKg)} × ${mark.reps} reps$date',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Text(rankingValueLabel(metric, mark.value), style: strong),
        ],
      ),
    );
  }
}

/// "80 kg", "93,3 kg" or "1,25× peso".
String rankingValueLabel(RankingMetric metric, double value) =>
    switch (metric) {
      RankingMetric.relativa =>
        '${value.toStringAsFixed(2).replaceAll('.', ',')}× peso',
      _ => formatKg((value * 10).round() / 10),
    };

/// Início panel: where the signed-in person stands per category (Carga tab).
/// "ver tudo" opens the full Ranking.
class RankingSummaryPanel extends StatefulWidget {
  const RankingSummaryPanel({super.key, required this.uid});

  final String uid;

  @override
  State<RankingSummaryPanel> createState() => _RankingSummaryPanelState();
}

class _RankingSummaryPanelState extends State<RankingSummaryPanel> {
  final RankingService _ranking = RankingService();
  final MachineCatalogService _catalog = MachineCatalogService();
  late final Stream<List<RankingEntry>> _entries = _ranking.watchEntries();
  late final Stream<List<MachineCatalogItem>> _items = _catalog.watchCatalog();
  late final Stream<Set<String>> _hidden = _ranking.watchHiddenUids();

  void _openRanking() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Ranking')),
        body: const RankingScreen(),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<RankingEntry>>(
      stream: _entries,
      builder: (context, entriesSnap) {
        return StreamBuilder<List<MachineCatalogItem>>(
          stream: _items,
          builder: (context, itemsSnap) {
            return StreamBuilder<Set<String>>(
              stream: _hidden,
              initialData: const {},
              builder: (context, hiddenSnap) {
                final lines = entriesSnap.hasData && itemsSnap.hasData
                    ? rankingSummary(
                        buildRankingBoards(
                          entries: entriesSnap.data!,
                          catalogById: indexMachineCatalog(itemsSnap.data!),
                          metric: RankingMetric.carga,
                          hiddenUids: hiddenSnap.data ?? const {},
                          top: 1000,
                        ),
                        widget.uid,
                      )
                    : null;
                return RankingSummaryView(lines: lines, onOpen: _openRanking);
              },
            );
          },
        );
      },
    );
  }
}

/// The panel body; [lines] null while loading.
class RankingSummaryView extends StatelessWidget {
  const RankingSummaryView({
    super.key,
    required this.lines,
    required this.onOpen,
  });

  final List<RankingSummaryLine>? lines;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = this.lines;
    return AppPanel(
      title: 'RANKING',
      trailing: TextButton(
        onPressed: onOpen,
        child: const Text('ver tudo ›'),
      ),
      child: lines == null
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            )
          : lines.isEmpty
              ? Text(
                  'Você ainda não está no ranking. Conclua um treino para entrar.',
                  style: theme.textTheme.bodySmall,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final line in lines)
                      InkWell(
                        onTap: onOpen,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: _SummaryLine(line: line),
                        ),
                      ),
                  ],
                ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({required this.line});

  final RankingSummaryLine line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final leader = line.leader;
    final first = line.position == 1;
    return Row(
      children: [
        SizedBox(
          width: 40,
          child: Text(
            '${line.position}º',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w900,
              color: first ? theme.colorScheme.primary : null,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${MachineCatalogCategory.display(line.category).toUpperCase()}'
                ' · ${line.machineName}',
                style: theme.textTheme.labelLarge,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                leader == null
                    ? 'de ${line.total} · líder'
                    : 'de ${line.total} · líder: ${leader.name} '
                        '${rankingValueLabel(RankingMetric.carga, leader.mark.value)}',
                style: theme.textTheme.bodySmall,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        Text(
          rankingValueLabel(RankingMetric.carga, line.mine.value),
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}

/// Tells who has no weighing why they are missing from the Relativa tab.
class _WeightPrompt extends StatelessWidget {
  const _WeightPrompt({required this.onRegister});

  final VoidCallback onRegister;

  @override
  Widget build(BuildContext context) {
    return AppPanel(
      title: 'VOCÊ AINDA NÃO APARECE AQUI',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Esta aba divide a carga pelo seu peso. Registre uma pesagem no '
            'Perfil e entre a partir do próximo treino concluído.',
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.monitor_weight_outlined),
            label: const Text('Registrar meu peso'),
            onPressed: onRegister,
          ),
        ],
      ),
    );
  }
}
