import 'dart:convert';

import 'package:flutter/material.dart';

import '../markdown/ai_message_renderer.dart';
import 'widget_tokens.dart';
import 'widget_placeholder.dart';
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
    ('Steps: slides with pictures', _fence('steps', {
      'id': 's2', 'title': 'Neapolitan pizza',
      'steps': [
        {'title': 'Mix the dough', 'body': "Combine **'00' flour**, water, salt and a little yeast until smooth.", 'image_query': 'mixing neapolitan pizza dough in bowl'},
        {'title': 'Ferment', 'body': 'Rest 8–24 h; cold fermentation deepens the flavour.', 'image_query': 'pizza dough balls fermenting'},
        {'title': 'Stretch by hand', 'body': 'Press from the centre out, keeping the rim airy. No rolling pin.', 'note': 'Never roll — it knocks the air out of the cornicione.', 'note_kind': 'warning', 'image_query': 'stretching pizza dough by hand'},
        {'title': 'Top and bake', 'body': 'San Marzano tomatoes, fior di latte, basil; bake 60–90 s at 450 °C+.', 'image_query': 'neapolitan pizza in wood fired oven'},
      ],
    })),
    ('Animated wave (real time)', _fence('function_plot', {
      'id': 'f3', 'title': 'Travelling waves & beats', 'subtitle': 'y = A·sin(k·x − ω·t)',
      'expressions': [
        {'label': 'Resultant y1 + y2', 'expr': 'A*sin(f1*x - w*t) + A*sin(f2*x - w*t + phi)'},
        {'label': 'Wave 1', 'expr': 'A*sin(f1*x - w*t)'},
        {'label': 'Wave 2', 'expr': 'A*sin(f2*x - w*t + phi)'},
      ],
      'params': [
        {'name': 'A', 'label': 'Amplitude', 'min': 0.2, 'max': 2, 'value': 1},
        {'name': 'f1', 'label': 'Frequency f1', 'min': 0.5, 'max': 6, 'value': 4},
        {'name': 'f2', 'label': 'Frequency f2', 'min': 0.5, 'max': 6, 'value': 5},
        {'name': 'w', 'label': 'Angular speed ω', 'min': 0, 'max': 6, 'value': 2},
        {'name': 'phi', 'label': 'Phase φ', 'min': 0, 'max': 6.28, 'value': 0},
      ],
      'x': {'min': 0, 'max': 6.28},
      'stats': [{'label': 'Beat frequency |f1 − f2|', 'expr': 'abs(f1 - f2)', 'unit': 'Hz'}],
    })),
    ('Network graph', _fence('network', {
      'id': 'n1', 'title': 'Service topology', 'subtitle': 'Drag a node and let go',
      'groups': [{'id': 'c', 'label': 'Clients'}, {'id': 'a', 'label': 'API'}, {'id': 'm', 'label': 'ML & data'}],
      'nodes': [
        {'id': 'web', 'label': 'Web app', 'group': 'c'}, {'id': 'mob', 'label': 'Mobile', 'group': 'c'}, {'id': 'cdn', 'label': 'CDN', 'group': 'c'},
        {'id': 'gw', 'label': 'API Gateway', 'group': 'a'}, {'id': 'auth', 'label': 'Auth', 'group': 'a'}, {'id': 'sse', 'label': 'SSE Router', 'group': 'a'},
        {'id': 'llm', 'label': 'LLM worker', 'group': 'm'}, {'id': 'vec', 'label': 'Vector DB', 'group': 'm'}, {'id': 'cache', 'label': 'Redis', 'group': 'm'},
      ],
      'edges': [
        {'source': 'web', 'target': 'gw', 'weight': 2}, {'source': 'mob', 'target': 'gw', 'weight': 2}, {'source': 'cdn', 'target': 'web'},
        {'source': 'gw', 'target': 'auth'}, {'source': 'gw', 'target': 'sse', 'weight': 3}, {'source': 'sse', 'target': 'llm', 'weight': 2},
        {'source': 'llm', 'target': 'vec'}, {'source': 'sse', 'target': 'cache'}, {'source': 'llm', 'target': 'cache'},
      ],
    })),
    ('Flowchart', _fence('flowchart', {
      'id': 'fc1', 'title': 'Login flow', 'subtitle': 'Walk through it or tap any step',
      'nodes': [
        {'id': 's', 'label': 'Open app', 'type': 'start'},
        {'id': 'in', 'label': 'Enter email & password', 'type': 'io', 'note': 'The form validates the email format before sending.'},
        {'id': 'chk', 'label': 'Credentials valid?', 'type': 'decision', 'note': 'The API compares the bcrypt hash.'},
        {'id': 'tries', 'label': 'Under 5 attempts?', 'type': 'decision'},
        {'id': 'tok', 'label': 'Issue JWT', 'type': 'process', 'code': '{"sub": 42, "exp": 1767225600}'},
        {'id': 'lock', 'label': 'Lock account 15 min', 'type': 'process'},
        {'id': 'home', 'label': 'Show dashboard', 'type': 'end'},
        {'id': 'bye', 'label': 'Show lockout message', 'type': 'end'},
      ],
      'edges': [
        {'from': 's', 'to': 'in'}, {'from': 'in', 'to': 'chk'},
        {'from': 'chk', 'to': 'tok', 'label': 'Yes'}, {'from': 'chk', 'to': 'tries', 'label': 'No'},
        {'from': 'tries', 'to': 'in', 'label': 'Yes'}, {'from': 'tries', 'to': 'lock', 'label': 'No'},
        {'from': 'tok', 'to': 'home'}, {'from': 'lock', 'to': 'bye'},
      ],
    })),
    ('System pipeline', _fence('pipeline', {
      'id': 'pl1', 'title': 'Voice assistant pipeline', 'subtitle': 'From microphone to streamed reply',
      'stats': [{'label': 'End-to-end latency', 'value': '64 ms'}],
      'stages': [
        {'title': 'Audio capture', 'subtitle': '16 kHz PCM', 'detail': 'Mono microphone frames via a WebAudio worklet ring buffer.',
         'payload': {'frame_id': 1042, 'sr': 16000, 'samples': 512}, 'stats': [{'label': 'Stage latency', 'value': '0 ms (buffer)'}]},
        {'title': 'Silero VAD', 'metric': '12 ms', 'detail': 'Voice activity detection gates silence before transcription.',
         'stats': [{'label': 'Stage latency', 'value': '12 ms'}]},
        {'title': 'Feature extraction', 'metric': '28 ms', 'detail': '80-channel log-Mel filterbank, 25 ms Hann window, 10 ms stride.',
         'payload': {'mel_bins': 80, 'frames': 32, 'hop': 160}, 'stats': [{'label': 'Stage latency', 'value': '28 ms'}]},
        {'title': 'Embed match', 'metric': '18 ms', 'detail': 'Cosine search against the intent index.', 'stats': [{'label': 'Stage latency', 'value': '18 ms'}]},
        {'title': 'SSE push', 'metric': '6 ms', 'detail': 'Tokens stream to the client over Server-Sent Events.', 'stats': [{'label': 'Stage latency', 'value': '6 ms'}]},
      ],
    })),
    ('Sankey flow', _fence('sankey', {
      'id': 'sk1', 'title': 'Request routing', 'unit': 'req/min', 'columns': ['Ingress', 'Router', 'LLM provider', 'Delivery'],
      'stats': [{'label': 'Total throughput', 'value': '1,000 req/min'}, {'label': 'Primary model', 'value': 'Gemini 48%'}],
      'nodes': [
        {'id': 'voice', 'label': 'Voice audio'}, {'id': 'text', 'label': 'Text + image'}, {'id': 'gw', 'label': 'FastAPI gateway'},
        {'id': 'gem', 'label': 'Gemini'}, {'id': 'grok', 'label': 'Groq'}, {'id': 'or', 'label': 'OpenRouter'},
        {'id': 'sse', 'label': 'SSE stream'}, {'id': 'cache', 'label': 'Vector cache'},
      ],
      'links': [
        {'source': 'voice', 'target': 'gw', 'value': 400}, {'source': 'text', 'target': 'gw', 'value': 600},
        {'source': 'gw', 'target': 'gem', 'value': 480}, {'source': 'gw', 'target': 'grok', 'value': 280}, {'source': 'gw', 'target': 'or', 'value': 240},
        {'source': 'gem', 'target': 'sse', 'value': 400}, {'source': 'gem', 'target': 'cache', 'value': 80},
        {'source': 'grok', 'target': 'sse', 'value': 230}, {'source': 'grok', 'target': 'cache', 'value': 50},
        {'source': 'or', 'target': 'sse', 'value': 190}, {'source': 'or', 'target': 'cache', 'value': 50},
      ],
    })),
    ('3D surface', _fence('surface3d', {
      'id': 'sf1', 'title': 'Ripple interference', 'subtitle': 'Drag to rotate',
      'expressions': [
        {'label': 'Ripple: A·cos(ω·r)·e^(−α·r²)', 'expr': 'A*cos(w*sqrt(x^2+y^2))*e^(-a*(x^2+y^2))'},
        {'label': 'Saddle: 0.3(x² − y²)', 'expr': '0.3*(x^2-y^2)+0.5*sin(w*x)*cos(w*y)'},
      ],
      'params': [
        {'name': 'w', 'label': 'Spatial frequency ω', 'min': 0.5, 'max': 5, 'value': 2.5},
        {'name': 'a', 'label': 'Radial damping α', 'min': 0.05, 'max': 1, 'value': 0.25},
        {'name': 'A', 'label': 'Amplitude A', 'min': 0.2, 'max': 2, 'value': 1.25},
      ],
      'x': {'min': -3, 'max': 3}, 'y': {'min': -3, 'max': 3},
    })),
    ('3D molecule', _fence('molecule3d', {
      'id': 'm1', 'title': 'Molecules & crystals', 'preset': 'benzene', 'presets': ['water', 'methane', 'nacl', 'silicon'],
    })),
    ('Stock (live data)', _fence('stock', {'id': 'sk', 'symbols': ['NVDA', 'AAPL', 'RELIANCE.NS'], 'range': '1M'})),
    ('Match score', _fence('match', {
      'id': 'mt1', 'title': '2nd T20I: India vs New Zealand', 'subtitle': 'Sample data · Hagley Oval, Christchurch',
      'result': 'India won by 4 wkts (1b rem)',
      'teams': [
        {'name': 'New Zealand', 'runs': 180, 'wickets': 5, 'overs': '20.0', 'crr': '9.00'},
        {'name': 'India', 'runs': 181, 'wickets': 6, 'overs': '19.5', 'crr': '9.12', 'target': 181},
      ],
      'overs': {
        'New Zealand': [7, 8, 5, 9, 7, 6, 5, 8, 7, 7, 8, 12, 9, 10, 8, 13, 10, 12, 14, 14],
        'India': [9, 6, 10, 8, 6, 7, 9, 7, 9, 6, 6, 9, 10, 11, 12, 13, 11, 13, 14, 6],
      },
      'wickets': {'New Zealand': [2, 5, 10, 15, 19], 'India': [4, 6, 11, 15, 18, 20]},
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
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        title: const Text('Widget gallery'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back, color: Colors.white70),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpace.xl),
              children: [
                // Loading cards shown while a widget's JSON is still streaming in.
                for (final type in const ['chart', 'function_plot', 'quiz', 'checklist'])
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 800),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: AppSpace.xl),
                          Text('Loading: $type', style: AppText.overline.copyWith(color: AppColors.textTertiary)),
                          GeneratingWidgetPlaceholder(type: type),
                        ],
                      ),
                    ),
                  ),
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
