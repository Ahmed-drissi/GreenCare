import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Lightweight, streaming-safe Markdown renderer for assistant replies.
///
/// Supports headings, paragraphs, bold/italic, inline code, links, fenced code
/// blocks, bullet/numbered lists, horizontal rules, and tables. Unclosed
/// delimiters or fences during live token streaming degrade cleanly.
class MarkdownText extends StatelessWidget {
  const MarkdownText({
    super.key,
    required this.data,
    required this.style,
  });

  final String data;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final blocks = _parseBlocks(data);
    if (blocks.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) SizedBox(height: blocks[i].topSpacing),
          _buildBlock(context, c, blocks[i]),
        ],
      ],
    );
  }

  Widget _buildBlock(BuildContext context, AppColors c, _MdBlock block) {
    switch (block) {
      case _HeadingBlock(:final level, :final text):
        final baseSize = style.fontSize ?? 14.5;
        final delta = switch (level) {
          1 => 4.0,
          2 => 2.5,
          3 => 1.5,
          _ => 0.5,
        };
        final headingStyle = style.copyWith(
          fontSize: baseSize + delta,
          fontWeight: FontWeight.w700,
          height: 1.35,
        );
        return Text.rich(_parseInline(text, headingStyle, c));

      case _ParagraphBlock(:final text):
        return Text.rich(_parseInline(text, style, c));

      case _ListItemBlock(:final marker, :final text, :final indent):
        return Padding(
          padding: EdgeInsets.only(left: indent * 12.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: marker.length > 2 ? 24 : 16,
                child: Text(
                  marker,
                  style: style.copyWith(
                    fontWeight: FontWeight.w600,
                    color: c.accent,
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(_parseInline(text, style, c)),
              ),
            ],
          ),
        );

      case _CodeBlock(:final code):
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(Gap.sm + 2),
          decoration: BoxDecoration(
            color: c.surfaceMuted,
            borderRadius: BorderRadius.circular(Radii.sm),
            border: Border.all(color: c.hairline),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              code,
              style: AppTheme.mono(
                size: (style.fontSize ?? 14) - 1.5,
                weight: FontWeight.w400,
                color: c.ink,
                height: 1.45,
              ),
            ),
          ),
        );

      case _TableBlock(:final headers, :final rows):
        final colCount = headers.length;
        if (colCount == 0) return const SizedBox.shrink();
        final headerStyle = style.copyWith(
          fontWeight: FontWeight.w700,
          fontSize: (style.fontSize ?? 14) - 0.5,
        );
        final cellStyle = style.copyWith(
          fontSize: (style.fontSize ?? 14) - 0.5,
        );

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.sm),
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder.all(color: c.hairline, width: 1),
              children: [
                TableRow(
                  decoration: BoxDecoration(color: c.surfaceMuted),
                  children: [
                    for (var col = 0; col < colCount; col++)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        child: Text.rich(
                          _parseInline(headers[col], headerStyle, c),
                        ),
                      ),
                  ],
                ),
                for (final row in rows)
                  TableRow(
                    children: [
                      for (var col = 0; col < colCount; col++)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Text.rich(
                            _parseInline(
                              col < row.length ? row[col] : '',
                              cellStyle,
                              c,
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );

      case _RuleBlock():
        return Divider(height: 1, color: c.hairline);
    }
  }

  List<_MdBlock> _parseBlocks(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final blocks = <_MdBlock>[];
    final paragraphLines = <String>[];

    void flushParagraph() {
      if (paragraphLines.isEmpty) return;
      blocks.add(_ParagraphBlock(paragraphLines.join('\n').trimRight()));
      paragraphLines.clear();
    }

    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      // Fenced code block (``` ... ``` or unclosed while streaming)
      if (trimmed.startsWith('```')) {
        flushParagraph();
        i++;
        final codeLines = <String>[];
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.add(lines[i]);
          i++;
        }
        if (i < lines.length && lines[i].trim().startsWith('```')) {
          i++;
        }
        blocks.add(_CodeBlock(codeLines.join('\n')));
        continue;
      }

      if (trimmed.isEmpty) {
        flushParagraph();
        i++;
        continue;
      }

      // Horizontal rule
      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        flushParagraph();
        blocks.add(const _RuleBlock());
        i++;
        continue;
      }

      // Heading (# .. ######)
      final headingMatch = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);
      if (headingMatch != null) {
        flushParagraph();
        blocks.add(
          _HeadingBlock(
            headingMatch.group(1)!.length,
            headingMatch.group(2)!.trim(),
          ),
        );
        i++;
        continue;
      }

      // Markdown table: header line with pipes followed by |---|---| separator
      if (trimmed.contains('|') &&
          i + 1 < lines.length &&
          _isTableSeparator(lines[i + 1].trim())) {
        flushParagraph();
        final headers = _splitTableRow(trimmed);
        i += 2;
        final rows = <List<String>>[];
        while (i < lines.length) {
          final rowLine = lines[i].trim();
          if (rowLine.isEmpty || !rowLine.contains('|')) break;
          rows.add(_splitTableRow(rowLine));
          i++;
        }
        blocks.add(_TableBlock(headers, rows));
        continue;
      }

      // Unordered list item (-, *, •)
      final bulletMatch = RegExp(r'^(\s*)[-*•]\s+(.+)$').firstMatch(line);
      if (bulletMatch != null) {
        flushParagraph();
        final spaces = bulletMatch.group(1)!.length;
        blocks.add(
          _ListItemBlock(
            marker: '•',
            text: bulletMatch.group(2)!.trim(),
            indent: spaces ~/ 2,
          ),
        );
        i++;
        continue;
      }

      // Ordered list item (1. , 2. )
      final numMatch = RegExp(r'^(\s*)(\d+\.)\s+(.+)$').firstMatch(line);
      if (numMatch != null) {
        flushParagraph();
        final spaces = numMatch.group(1)!.length;
        blocks.add(
          _ListItemBlock(
            marker: numMatch.group(2)!,
            text: numMatch.group(3)!.trim(),
            indent: spaces ~/ 2,
          ),
        );
        i++;
        continue;
      }

      paragraphLines.add(line);
      i++;
    }

    flushParagraph();
    return blocks;
  }

  bool _isTableSeparator(String line) {
    if (!line.contains('-')) return false;
    return RegExp(r'^\|?(\s*:?-{2,}:?\s*\|)+\s*:?-{2,}:?\s*\|?$')
            .hasMatch(line) ||
        RegExp(r'^\|?\s*:?-{2,}:?\s*\|?$').hasMatch(line);
  }

  List<String> _splitTableRow(String line) {
    var inner = line.trim();
    if (inner.startsWith('|')) inner = inner.substring(1);
    if (inner.endsWith('|')) inner = inner.substring(0, inner.length - 1);
    return inner.split('|').map((cell) => cell.trim()).toList();
  }

  TextSpan _parseInline(String input, TextStyle baseStyle, AppColors c) {
    final children = <InlineSpan>[];
    var index = 0;

    void addPlain(String text) {
      if (text.isEmpty) return;
      children.add(TextSpan(text: text, style: baseStyle));
    }

    while (index < input.length) {
      // Inline code `...`
      if (input.startsWith('`', index)) {
        final end = input.indexOf('`', index + 1);
        if (end != -1) {
          final code = input.substring(index + 1, end);
          children.add(
            TextSpan(
              text: ' $code ',
              style: AppTheme.mono(
                size: (baseStyle.fontSize ?? 14) - 1.5,
                weight: FontWeight.w500,
                color: c.ink,
              ).copyWith(backgroundColor: c.surfaceMuted),
            ),
          );
          index = end + 1;
          continue;
        }
      }

      // Bold **...** or __...__
      if (input.startsWith('**', index) || input.startsWith('__', index)) {
        final delim = input.substring(index, index + 2);
        final end = input.indexOf(delim, index + 2);
        if (end != -1) {
          final inner = input.substring(index + 2, end);
          children.add(
            _parseInline(
              inner,
              baseStyle.copyWith(fontWeight: FontWeight.w700),
              c,
            ),
          );
          index = end + 2;
          continue;
        }
      }

      // Markdown link [label](url)
      if (input.startsWith('[', index)) {
        final closeBracket = input.indexOf(']', index + 1);
        if (closeBracket != -1 &&
            closeBracket + 1 < input.length &&
            input[closeBracket + 1] == '(') {
          final closeParen = input.indexOf(')', closeBracket + 2);
          if (closeParen != -1) {
            final label = input.substring(index + 1, closeBracket);
            children.add(
              TextSpan(
                text: label,
                style: baseStyle.copyWith(
                  color: c.accent,
                  decoration: TextDecoration.underline,
                  decorationColor: c.accent,
                ),
              ),
            );
            index = closeParen + 1;
            continue;
          }
        }
      }

      // Italic *...* or _..._ (avoid splitting snake_case identifiers)
      final ch = input[index];
      if ((ch == '*' || ch == '_') &&
          !(ch == '_' &&
              index > 0 &&
              RegExp(r'[a-zA-Z0-9]').hasMatch(input[index - 1]))) {
        final end = input.indexOf(ch, index + 1);
        if (end != -1 && end > index + 1) {
          final inner = input.substring(index + 1, end);
          children.add(
            _parseInline(
              inner,
              baseStyle.copyWith(fontStyle: FontStyle.italic),
              c,
            ),
          );
          index = end + 1;
          continue;
        }
      }

      // Consume plain characters up to the next potential delimiter.
      var next = index + 1;
      while (next < input.length) {
        final cChar = input[next];
        if (cChar == '`' || cChar == '*' || cChar == '_' || cChar == '[') {
          break;
        }
        next++;
      }
      addPlain(input.substring(index, next));
      index = next;
    }

    return TextSpan(children: children, style: baseStyle);
  }
}

sealed class _MdBlock {
  const _MdBlock();
  double get topSpacing => 8.0;
}

class _HeadingBlock extends _MdBlock {
  const _HeadingBlock(this.level, this.text);
  final int level;
  final String text;

  @override
  double get topSpacing => 10.0;
}

class _ParagraphBlock extends _MdBlock {
  const _ParagraphBlock(this.text);
  final String text;
}

class _ListItemBlock extends _MdBlock {
  const _ListItemBlock({
    required this.marker,
    required this.text,
    this.indent = 0,
  });

  final String marker;
  final String text;
  final int indent;

  @override
  double get topSpacing => 4.0;
}

class _CodeBlock extends _MdBlock {
  const _CodeBlock(this.code);
  final String code;
}

class _TableBlock extends _MdBlock {
  const _TableBlock(this.headers, this.rows);
  final List<String> headers;
  final List<List<String>> rows;
}

class _RuleBlock extends _MdBlock {
  const _RuleBlock();
}
