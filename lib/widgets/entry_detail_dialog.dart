import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import 'localized_text.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';

/// Whether a detail value means "nothing was entered".
bool isBlankAnswer(String value) {
  final v = value.trim();
  return v.isEmpty || v == '-';
}

Future<void> showEntryDetails(
  BuildContext context, {
  required String title,
  required Map<String, String> rows,
  String? filledBy,
  String createdAt = '',
}) {
  // The scouter is shown at the top instead of in the list.
  final shown = {
    for (final e in rows.entries)
      if (filledBy == null || e.key != 'Scouter') e.key: e.value,
  };
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Theme.of(ctx).colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: Theme.of(ctx).dividerColor),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (filledBy != null) ...[
                FilledByBanner(name: filledBy, createdAt: createdAt),
                const SizedBox(height: 12),
              ],
              ...shown.entries.map((e) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Translate first: the uppercase label is not a key.
                          Text(LocaleService.instance.text(e.key).toUpperCase(),
                              style: const TextStyle(
                                  fontSize: 10,
                                  letterSpacing: 1.2,
                                  fontWeight: FontWeight.w600,
                                  color: Elysium.primary)),
                          const SizedBox(height: 2),
                          if (isBlankAnswer(e.value))
                            Text(
                              'Left blank',
                              style: TextStyle(
                                color: Elysium.warning,
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          else
                            Text(e.value),
                        ],
                      ),
                    )),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
      ],
    ),
  );
}

/// "Left blank" under a question nobody answered (submitted forms).
class LeftBlankLabel extends StatelessWidget {
  const LeftBlankLabel({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(top: 4),
        child: Text(
          'Left blank',
          style: TextStyle(
            color: Elysium.warning,
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
}

/// "Filled in by NAME · date" at the top of a submitted form.
class FilledByBanner extends StatelessWidget {
  final String name;

  /// ISO time the form was created ('' = unknown).
  final String createdAt;

  /// A Leader is changing the form.
  final bool editing;

  const FilledByBanner({
    super.key,
    required this.name,
    required this.createdAt,
    this.editing = false,
  });

  static String formatTime(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    final when = formatTime(createdAt);
    final color = editing ? Elysium.warning : Elysium.primary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      color: color.withValues(alpha: 0.12),
      child: Row(
        children: [
          Icon(editing ? Icons.edit_rounded : Icons.person_rounded,
              color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                material.Text(
                  '${t('Filled in by')} ${name.trim().isEmpty ? '?' : name.trim()}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (when.isNotEmpty || editing)
                  material.Text(
                    [
                      if (when.isNotEmpty) '\u2066$when\u2069',
                      if (editing) t('Editing: changes are saved for everyone'),
                    ].join(' · '),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Elysium.mutedOf(context),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Theme.of(ctx).colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: Theme.of(ctx).dividerColor),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      content: Text(message),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Elysium.danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return res ?? false;
}
