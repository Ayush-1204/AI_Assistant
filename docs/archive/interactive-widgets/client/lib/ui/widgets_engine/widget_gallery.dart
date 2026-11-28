import 'dart:convert';

import 'package:flutter/material.dart';

import '../markdown/ai_message_renderer.dart';
import '../theme/app_tokens.dart';
import '../theme/app_widgets.dart';
import 'widget_scope.dart';

/// Debug-only review page (open /#/widget-gallery in a debug build): every widget type and
/// chart kind rendered from sample JSON through the real markdown → fence → widget path.
class WidgetGalleryPage extends StatelessWidget {
  const WidgetGalleryPage({super.key});

  static String _fence(String type, Map<String, dynamic> data) => '```widget:$type\n${jsonEncode(data)}\n```';

  static final List<(String, String)> _samples = [
    ('Checklist', _fence('checklist', {
      'id': 'c1', 'title': 'Widget exploration checklist',
      'items': [
        {'id': 'a', 'text': 'Test the interactive checklist', 'checked': true},
        {'id': 'b', 'text': 'Drag the sliders on the wave plot', 'checked': false},
        {'id': 'c', 'text': 'Take the quiz', 'checked': false},
      ],
    })),
    ('Steps', _fence('steps', {
      'id': 's1', 'title': 'Deploy the API',
      'steps': [
        {'title': 'Initialize the FastAPI backend', 'body': 'Create the SSE endpoint and configure **CORS**.'},
        {'title': 'Load models at startup', 'body': 'Use the lifespan hook, not the request handler.', 'note': 'Avoid loading weights per request.', 'note_kind': 'warning'},
        {'title': 'Verify telemetry', 'body': 'Inspect the latency breakdown.'},
      ],
    })),
    ('Timeline', _fence('timeline', {
      'id': 't1',
      'events': [
        {'date': '1979', 'title': 'Walkman TPS-L2', 'body': 'Portable personal audio arrives.'},
        {'date': '1999–2001', 'title': 'The MP3 era', 'body': 'Lossy compression shrinks files by 90%.'},
        {'date': '2015–2021', 'title': 'Hi-res streaming', 'body': 'Lossless goes mainstream.'},
      ],
    })),
    ('Stats', _fence('stats', {
      'id': 'st1',
      'items': [
        {'label': 'Year 10 balance', 'value': '\$108,509', 'delta': '+55%'},
        {'label': 'Principal', 'value': '\$70,000'},
        {'label': 'Interest earned', 'value': '\$38,509', 'delta': '-3%'},
      ],
    })),
    ..._chartSamples(),
    ('Heatmap', _fence('heatmap', {
      'id': 'h1', 'title': 'Commits per weekday',
      'rows': ['Week 1', 'Week 2', 'Week 3'], 'cols': ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'],
      'values': [[3, 5, 2, 8, 1], [4, 7, 6, 2, 0], [9, 1, 3, 5, 6]],
    })),
    ('Treemap', _fence('treemap', {
      'id': 'tm1', 'title': 'Monthly spend', 'unit': '₹',
      'items': [
        {'label': 'Rent', 'value': 18000}, {'label': 'Food', 'value': 9000}, {'label': 'Travel', 'value': 4000},
        {'label': 'Subscriptions', 'value': 1500}, {'label': 'Books', 'value': 1200}, {'label': 'Misc', 'value': 2500},
      ],
    })),
    ('Gauge', _fence('gauge', {'id': 'g1', 'title': 'Savings goal', 'label': 'of ₹2L', 'value': 132000, 'min': 0, 'max': 200000, 'target': 150000, 'unit': '₹'})),
    ('Function plot', _fence('function_plot', {
      'id': 'f1', 'title': 'Wave superposition', 'subtitle': 'Drag the sliders',
      'expressions': [
        {'label': 'y1 + y2', 'expr': 'A*sin(f1*x) + A*sin(f2*x + phi*pi/180)'},
        {'label': 'Wave 1', 'expr': 'A*sin(f1*x)'},
        {'label': 'Wave 2', 'expr': 'A*sin(f2*x + phi*pi/180)'},
      ],
      'params': [
        {'name': 'f1', 'label': 'Frequency f1', 'min': 1, 'max': 10, 'value': 4, 'step': 0.5, 'unit': 'Hz'},
        {'name': 'f2', 'label': 'Frequency f2', 'min': 1, 'max': 10, 'value': 5, 'step': 0.5, 'unit': 'Hz'},
        {'name': 'phi', 'label': 'Phase shift', 'min': 0, 'max': 360, 'value': 0, 'step': 5, 'unit': '°'},
        {'name': 'A', 'label': 'Amplitude', 'min': 0.5, 'max': 2, 'value': 1, 'step': 0.1},
      ],
      'x': {'min': 0, 'max': 6.28},
      'stats': [
        {'label': 'Beat frequency |f1 − f2|', 'expr': 'abs(f1 - f2)', 'unit': 'Hz'},
        {'label': 'Peak resultant', 'expr': '2*A', 'unit': 'A'},
      ],
    })),
    ('Parametric plot', _fence('function_plot', {
      'id': 'f2', 'title': 'Lissajous curve', 'mode': 'parametric',
      'expressions': [{'label': 'Lissajous', 'x': 'sin(a*t)', 'y': 'sin(b*t)'}],
      'params': [{'name': 'a', 'min': 1, 'max': 6, 'value': 3, 'step': 1}, {'name': 'b', 'min': 1, 'max': 6, 'value': 2, 'step': 1}],
      't': {'min': 0, 'max': 6.2832},
    })),
    ('Quiz', _fence('quiz', {
      'id': 'q1', 'title': 'Knowledge check',
      'questions': [
        {'q': 'Which visualization suits hierarchical part-to-whole data?', 'options': ['Scatter plot', 'Treemap', 'Line chart', 'Histogram'], 'answer': 1, 'explanation': 'Treemaps nest rectangles by size.'},
        {'q': 'What does SSE stand for?', 'options': ['Server-Sent Events', 'Secure Socket Exchange', 'Simple Stream Encoding', 'Session State Engine'], 'answer': 0, 'explanation': 'A one-way HTTP event stream.'},
      ],
    })),
    ('Tabs', _fence('tabs', {
      'id': 'tb1', 'title': 'Compound growth explorer', 'subtitle': '10-year projection',
      'tabs': [
        {'label': 'Interactive graph', 'widget': {'type': 'chart', 'kind': 'stacked_bar', 'unit': '\$',
          'x': ['Y1', 'Y2', 'Y3', 'Y4', 'Y5', 'Y6', 'Y7', 'Y8', 'Y9', 'Y10'],
          'series': [
            {'name': 'Principal', 'values': [7000, 14000, 21000, 28000, 35000, 42000, 49000, 56000, 63000, 70000]},
            {'name': 'Interest', 'values': [300, 1100, 2400, 4200, 6600, 9700, 13500, 18200, 23900, 38509]},
          ],
          'stats': [{'label': 'Final balance', 'value': '\$108,509'}, {'label': 'Interest', 'value': '\$38,509'}]}},
        {'label': 'MCQ quiz', 'widget': {'type': 'quiz', 'questions': [
          {'q': 'Compound interest grows…', 'options': ['Linearly', 'Exponentially', 'Not at all', 'Randomly'], 'answer': 1},
        ]}},
      ],
    })),
    ('Suggestions', _fence('suggestions', {
      'id': 'sg1',
      'items': [
        {'label': 'Build a bass fretboard frequency explorer', 'prompt': 'Build an interactive bass fretboard frequency explorer'},
        {'label': 'Simulate gradient descent on a loss surface', 'prompt': 'Plot gradient descent on a 2D loss function with sliders'},
        {'label': 'Quiz me on operating systems', 'prompt': 'Quiz me on operating systems'},
      ],
    })),
  ];

  static List<(String, String)> _chartSamples() {
    final x = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'];
    final two = [
      {'name': 'Revenue', 'values': [12, 15, 14, 19, 23, 27]},
      {'name': 'Costs', 'values': [8, 9, 11, 10, 12, 13]},
    ];
    Map<String, dynamic> c(String kind, Map<String, dynamic> extra) =>
        {'id': 'ch_$kind', 'kind': kind, 'title': 'Chart · $kind', 'unit': '\$', ...extra};
    return [
      for (final k in ['bar', 'hbar', 'grouped_bar', 'stacked_bar', 'line', 'multi_line', 'area', 'stacked_area', 'step_line'])
        ('Chart: $k', _fence('chart', c(k, {'x': x, 'series': k == 'bar' || k == 'hbar' || k == 'line' || k == 'area' || k == 'step_line' ? [two.first] : two}))),
      ('Chart: pie', _fence('chart', c('pie', {'x': ['Rent', 'Food', 'Travel', 'Other'], 'series': [{'name': 'Spend', 'values': [45, 25, 15, 15]}]}))),
      ('Chart: donut', _fence('chart', c('donut', {'x': ['iOS', 'Android', 'Web'], 'series': [{'name': 'Users', 'values': [38, 52, 10]}]}))),
      ('Chart: radar', _fence('chart', c('radar', {'x': ['Speed', 'Power', 'Range', 'Comfort', 'Price'], 'series': [
        {'name': 'Car A', 'values': [8, 6, 7, 5, 4]}, {'name': 'Car B', 'values': [6, 8, 5, 7, 6]}]}))),
      ('Chart: scatter', _fence('chart', c('scatter', {'series': [
        {'name': 'Group A', 'values': [[1, 2], [2, 3.5], [3, 3], [4, 5.5], [5, 6]]},
        {'name': 'Group B', 'values': [[1, 5], [2, 4], [3, 6.5], [4, 4.5], [5, 3]]}]}))),
      ('Chart: bubble', _fence('chart', c('bubble', {'series': [{'name': 'Markets', 'values': [[1, 3, 20], [2, 5, 60], [4, 2, 35], [5, 6, 90]]}]}))),
      ('Chart: candlestick', _fence('chart', c('candlestick', {'x': ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'], 'series': [
        {'name': 'NIFTY', 'values': [[100, 110, 95, 105], [105, 112, 101, 103], [103, 108, 98, 107], [107, 115, 104, 113], [113, 116, 109, 110]]}]}))),
      ('Chart: histogram', _fence('chart', c('histogram', {'bins': 8, 'unit': null, 'series': [
        {'name': 'Scores', 'values': [55, 62, 64, 68, 70, 71, 72, 74, 75, 76, 78, 80, 81, 83, 85, 88, 90, 94]}]}))),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          AppPageHeader(
            title: 'Widget gallery',
            leading: IconButton(
              tooltip: 'Back',
              icon: const Icon(Icons.arrow_back, color: Colors.white70),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpace.xl),
              children: [
                for (final (name, md) in _samples)
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 800),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: AppSpace.xl),
                          Text(name, style: AppText.overline.copyWith(color: AppColors.textTertiary)),
                          WidgetBlockScope(
                            onPrompt: (p) => ScaffoldMessenger.of(context)
                                .showSnackBar(SnackBar(content: Text('Would send: $p'), behavior: SnackBarBehavior.floating, width: 420)),
                            child: AiMessageRenderer(text: md, isAssistant: true),
                          ),
                        ],
                      ),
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
