import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Only the five primary destinations rendered in HomeShell. Calls are a
/// nested Contacts screen, not a sixth bottom-navigation destination.
enum SocoTab { chat, contacts, feed, market, profile, discover }

class MobileShellState {
  const MobileShellState({
    this.tab = SocoTab.chat,
    this.conversationOpen = false,
    this.unreadTotal = 0,
  });

  final SocoTab tab;
  final bool conversationOpen;
  final int unreadTotal;

  bool hideBottomNavigation({required bool compact}) =>
      compact && tab == SocoTab.chat && conversationOpen;

  MobileShellState copyWith({
    SocoTab? tab,
    bool? conversationOpen,
    int? unreadTotal,
  }) => MobileShellState(
    tab: tab ?? this.tab,
    conversationOpen: conversationOpen ?? this.conversationOpen,
    unreadTotal: unreadTotal ?? this.unreadTotal,
  );
}

/// Presentation state is scoped to the authenticated Api instance through
/// the app's ProviderScope. Never retain a previous user's navigation state.
class MobileShellNotifier extends Notifier<MobileShellState> {
  /// IA-006: Chat keeps its open conversation while another tab is shown,
  /// so returning to Chat restores it instead of resetting the inbox.
  bool _chatConversationOpen = false;

  @override
  MobileShellState build() {
    _chatConversationOpen = false;
    return const MobileShellState();
  }

  void select(SocoTab destination) {
    if (state.tab == SocoTab.chat && destination != SocoTab.chat) {
      _chatConversationOpen = state.conversationOpen;
    }
    state = state.copyWith(
      tab: destination,
      conversationOpen: destination == SocoTab.chat
          ? (state.tab == SocoTab.chat
                ? state.conversationOpen
                : _chatConversationOpen)
          : false,
    );
  }

  void openConversation() {
    state = state.copyWith(tab: SocoTab.chat);
  }

  void setConversationOpen(bool value) {
    _chatConversationOpen = value;
    if (state.conversationOpen == value) return;
    state = state.copyWith(conversationOpen: value);
  }

  void setUnreadTotal(int value) {
    final count = value < 0 ? 0 : value;
    if (state.unreadTotal == count) return;
    state = state.copyWith(unreadTotal: count);
  }

  void resetConversation() {
    _chatConversationOpen = false;
    state = state.copyWith(tab: SocoTab.chat, conversationOpen: false);
  }
}

final mobileShellProvider =
    NotifierProvider<MobileShellNotifier, MobileShellState>(
      MobileShellNotifier.new,
    );
