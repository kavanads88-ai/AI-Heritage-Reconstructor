import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/constants/app_constants.dart';
import '../core/services/api_service.dart';
import '../core/theme/app_colors.dart';
import '../core/widgets/app_button.dart';
import '../core/widgets/app_card.dart';
import '../core/widgets/disclaimer_banner.dart';
import '../core/widgets/empty_state.dart';
import '../core/widgets/error_banner.dart';
import '../core/widgets/heritage_image.dart';
import '../core/widgets/loading_widgets.dart';
import '../core/widgets/status_chip.dart';
import '../models/api_models.dart';
import '../providers/settings_provider.dart';

/// Displays the history of photographs scanned by the user.
class ScanHistoryScreen extends StatefulWidget {
  const ScanHistoryScreen({super.key});

  @override
  State<ScanHistoryScreen> createState() => _ScanHistoryScreenState();
}

class _ScanHistoryScreenState extends State<ScanHistoryScreen> {
  late Future<List<ScanHistoryRecord>> _future;

  @override
  void initState() {
    super.initState();
    _future = _fetch();
  }

  Future<List<ScanHistoryRecord>> _fetch() {
    return context.read<AppSettings>().api.getScanHistory();
  }

  void _reload() => setState(() => _future = _fetch());

  Future<void> _clearHistory() async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Clear Scan History?'),
        content: const Text('This will delete all previous scan records. This action cannot be undone.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.terracotta),
            child: const Text('Clear'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    try {
      final HeritageApi api = context.read<AppSettings>().api;
      await api.clearScanHistory();
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to clear history: $e')));
      }
    }
  }

  void _showRecordDetails(ScanHistoryRecord rec) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (BuildContext ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(rec.prediction, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                StatusChip(
                  label: rec.isValidMonument ? 'Recognized' : 'Unknown',
                  color: rec.isValidMonument ? AppColors.sageDark : AppColors.terracotta,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Confidence Score: ${rec.confidencePercentage}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Scanned File: ${rec.filename}', style: const TextStyle(color: Colors.black54, fontSize: 13)),
            const SizedBox(height: 4),
            Text('Timestamp: ${rec.timestamp}', style: const TextStyle(color: Colors.black54, fontSize: 13)),
            if (rec.damageAreaPercent > 0) ...<Widget>[
              const SizedBox(height: 8),
              Text('Surface Wear Area: ${rec.damageAreaPercent.toStringAsFixed(2)}%', style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('Flagged Regions: ${rec.regionsFound} region(s)', style: const TextStyle(fontSize: 13)),
            ],
            const SizedBox(height: 16),
            DisclaimerBanner(text: rec.disclaimer ?? Disclaimers.damage),
            const SizedBox(height: 16),
            AppButton(
              label: 'Close',
              icon: Icons.close,
              style: AppButtonStyle.secondary,
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Photo Scan History'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Clear Scan History',
            onPressed: _clearHistory,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: FutureBuilder<List<ScanHistoryRecord>>(
              future: _future,
              builder: (BuildContext context, AsyncSnapshot<List<ScanHistoryRecord>> snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const LoadingIndicator(message: 'Loading scan history…');
                }
                if (snap.hasError) {
                  return ErrorBanner(
                    title: 'Scan history unavailable',
                    message: 'Could not retrieve scan history from backend: ${snap.error}',
                    onRetry: _reload,
                  );
                }

                final List<ScanHistoryRecord> records = snap.data ?? <ScanHistoryRecord>[];

                if (records.isEmpty) {
                  return EmptyState(
                    icon: Icons.history_outlined,
                    title: 'No scans yet',
                    message: 'Scan or upload a photograph to record your identification and damage results here.',
                    action: AppButton(
                      label: 'Scan Monument Now',
                      icon: Icons.camera_alt,
                      expand: false,
                      onPressed: () => Navigator.pop(context),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: records.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (BuildContext context, int index) {
                    final ScanHistoryRecord rec = records[index];
                    return AppCard(
                      child: InkWell(
                        onTap: () => _showRecordDetails(rec),
                        child: Row(
                          children: <Widget>[
                            // Thumbnail Widget
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 64,
                                height: 64,
                                child: rec.thumbnailB64 != null && rec.thumbnailB64!.isNotEmpty
                                    ? Image.memory(base64Decode(rec.thumbnailB64!), fit: BoxFit.cover)
                                    : HeritageImage(
                                        networkUrl: null,
                                        assetPath: AppConfig.bundledImageAsset('stone_chariot', 'present'),
                                        placeholderLabel: rec.prediction,
                                      ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    rec.prediction,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${rec.confidencePercentage} match • ${rec.filename}',
                                    style: const TextStyle(color: Colors.black54, fontSize: 12.5),
                                  ),
                                  if (rec.damageAreaPercent > 0)
                                    Text(
                                      'Surface Wear: ${rec.damageAreaPercent.toStringAsFixed(1)}%',
                                      style: const TextStyle(color: AppColors.terracotta, fontSize: 12, fontWeight: FontWeight.w600),
                                    ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right, color: Colors.black38),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
