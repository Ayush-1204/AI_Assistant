import 'dart:convert';

import 'package:flutter/material.dart';

import 'basic_widgets.dart';
import 'chart_widgets.dart';
import 'flowchart.dart';
import 'function_plot.dart';
import 'match.dart';
import 'molecule3d.dart';
import 'network_graph.dart';
import 'pipeline.dart';
import 'sankey.dart';
import 'stock.dart';
import 'surface3d.dart';
import 'widget_placeholder.dart';
import 'widget_scope.dart';

/// Every `widget:<type>` the assistant can emit. Keep in sync with the INTERACTIVE WIDGETS
/// section of the backend system prompt (services/ai/context/context_builder.py).
const Set<String> kInteractiveWidgetTypes = {
  'checklist', 'steps', 'timeline', 'stats', 'chart', 'heatmap', 'treemap', 'gauge',
  'function_plot', 'quiz', 'tabs', 'suggestions', 'network',
  'flowchart', 'pipeline', 'sankey', 'surface3d', 'molecule3d', 'stock', 'match',
};

/// Builds the widget for [type] from its JSON, or null if the type is unknown.
/// [embedded] drops the outer card when nested inside `tabs`.
Widget? buildInteractiveWidget(String type, Map<String, dynamic> data, {bool embedded = false}) {
  switch (type.trim().toLowerCase()) {
    case 'checklist':
      return ChecklistBlock(data: data);
    case 'steps':
      return StepsBlock(data: data);
    case 'timeline':
      return TimelineBlock(data: data);
    case 'stats':
      return StatsBlock(data: data, embedded: embedded);
    case 'chart':
      return ChartBlock(data: data, embedded: embedded);
    case 'heatmap':
      return HeatmapBlock(data: data, embedded: embedded);
    case 'treemap':
      return TreemapBlock(data: data, embedded: embedded);
    case 'gauge':
      return GaugeBlock(data: data, embedded: embedded);
    case 'function_plot':
      return FunctionPlotBlock(data: data, embedded: embedded);
    case 'quiz':
      return QuizBlock(data: data, embedded: embedded);
    case 'tabs':
      return TabsBlock(data: data);
    case 'suggestions':
      return SuggestionsBlock(data: data);
    case 'network':
      return NetworkGraphBlock(data: data, embedded: embedded);
    case 'flowchart':
      return FlowchartBlock(data: data, embedded: embedded);
    case 'pipeline':
      return PipelineBlock(data: data, embedded: embedded);
    case 'sankey':
      return SankeyBlock(data: data, embedded: embedded);
    case 'surface3d':
      return Surface3DBlock(data: data, embedded: embedded);
    case 'molecule3d':
      return Molecule3DBlock(data: data, embedded: embedded);
    case 'stock':
      return StockBlock(data: data, embedded: embedded);
    case 'match':
      return MatchBlock(data: data, embedded: embedded);
  }
  return null;
}

/// Renders a ```widget:<type> fenced block from a chat message.
///
/// - Valid JSON of a known type → the interactive widget.
/// - Message still streaming and JSON incomplete → "Generating interactive visual…".
/// - Anything else → [fallback] (the normal code block), so a malformed widget never breaks a reply.
class InteractiveWidgetBlock extends StatelessWidget {
  final String type;
  final String source;
  final Widget fallback;

  const InteractiveWidgetBlock({super.key, required this.type, required this.source, required this.fallback});

  @override
  Widget build(BuildContext context) {
    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(source);
      if (decoded is Map) data = Map<String, dynamic>.from(decoded);
    } catch (_) {
      data = null;
    }

    if (data == null) {
      final streaming = WidgetBlockScope.maybeOf(context)?.isStreaming ?? false;
      return streaming ? GeneratingWidgetPlaceholder(type: type) : fallback;
    }

    // Unknown type → plain code block. Each block reads its JSON defensively (asText/asDouble/
    // asMapList), so odd shapes degrade to empty sections instead of throwing.
    return buildInteractiveWidget(type, data) ?? fallback;
  }
}
