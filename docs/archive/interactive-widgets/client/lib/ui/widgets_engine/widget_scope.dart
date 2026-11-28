import 'package:flutter/widgets.dart';

/// Gives interactive widget blocks inside a chat message the context they need:
/// which stored message they live in (for saving checklist ticks), whether that message
/// is still streaming (to show a placeholder for half-received JSON), and how to send a
/// follow-up prompt (suggestion cards).
class WidgetBlockScope extends InheritedWidget {
  final int? conversationId;
  final int? messageIndex;
  final bool isStreaming;
  final void Function(String prompt)? onPrompt;

  const WidgetBlockScope({
    super.key,
    required super.child,
    this.conversationId,
    this.messageIndex,
    this.isStreaming = false,
    this.onPrompt,
  });

  static WidgetBlockScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WidgetBlockScope>();

  @override
  bool updateShouldNotify(WidgetBlockScope oldWidget) =>
      conversationId != oldWidget.conversationId ||
      messageIndex != oldWidget.messageIndex ||
      isStreaming != oldWidget.isStreaming;
}
