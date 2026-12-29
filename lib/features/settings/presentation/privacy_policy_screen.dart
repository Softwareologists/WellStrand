import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

class PrivacyPolicyScreen extends StatefulWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  State<PrivacyPolicyScreen> createState() => _PrivacyPolicyScreenState();
}

class _PrivacyPolicyScreenState extends State<PrivacyPolicyScreen> {
  late Future<String> _policyFuture = _loadPolicy();

  Future<String> _loadPolicy() => rootBundle.loadString('PRIVACY.md');

  void _retry() {
    setState(() {
      _policyFuture = _loadPolicy();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final layout = context.layoutTokens;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsPrivacyPolicyTitle)),
      body: ReadableWidthContainer(
        child: FutureBuilder<String>(
          future: _policyFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: LoadingIndicator());
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.settingsPrivacyPolicyLoadError,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _retry,
                        child: Text(l10n.commonRetry),
                      ),
                    ],
                  ),
                ),
              );
            }

            final blocks = _parseMarkdownBlocks(snapshot.data!);
            return ListView.builder(
              padding: EdgeInsets.fromLTRB(
                layout.pageHorizontalPadding,
                12,
                layout.pageHorizontalPadding,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: blocks.length,
              itemBuilder: (context, index) {
                final block = blocks[index];
                return switch (block.level) {
                  1 => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SelectableText(
                      block.text,
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                  2 => Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 8),
                    child: SelectableText(
                      block.text,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  3 => Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 6),
                    child: SelectableText(
                      block.text,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  _ => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SelectableText(
                      block.text,
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                    ),
                  ),
                };
              },
            );
          },
        ),
      ),
    );
  }
}

class _MarkdownBlock {
  const _MarkdownBlock({required this.level, required this.text});

  final int level;
  final String text;
}

final RegExp _markdownLinkPattern = RegExp(r'\[([^\]]+)\]\(([^)]+)\)');

List<_MarkdownBlock> _parseMarkdownBlocks(String markdown) {
  final blocks = <_MarkdownBlock>[];
  final paragraph = <String>[];

  void flushParagraph() {
    if (paragraph.isEmpty) return;
    blocks.add(
      _MarkdownBlock(level: 0, text: _formatInline(paragraph.join(' '))),
    );
    paragraph.clear();
  }

  for (final rawLine in markdown.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) {
      flushParagraph();
      continue;
    }
    if (line.startsWith('### ')) {
      flushParagraph();
      blocks.add(
        _MarkdownBlock(level: 3, text: _formatInline(line.substring(4))),
      );
    } else if (line.startsWith('## ')) {
      flushParagraph();
      blocks.add(
        _MarkdownBlock(level: 2, text: _formatInline(line.substring(3))),
      );
    } else if (line.startsWith('# ')) {
      flushParagraph();
      blocks.add(
        _MarkdownBlock(level: 1, text: _formatInline(line.substring(2))),
      );
    } else {
      paragraph.add(line);
    }
  }
  flushParagraph();
  return blocks;
}

String _formatInline(String text) {
  final withLinks = text.replaceAllMapped(
    _markdownLinkPattern,
    (match) => '${match.group(1)} (${match.group(2)})',
  );
  return withLinks.replaceAll('*', '');
}
