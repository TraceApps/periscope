import '../../../l10n/l10n.dart';

/// Where an agent's update has got to, in words, from the server's
/// `update` ({state, percent, detail}) as the agent said it; null for none.
/// The web console's updateStatus (web/src/lib/updates.js) says the same.
({String text, int? percent, bool failed, String detail})? updateStatus(
  AppLocalizations l,
  Map<String, Object?>? u,
) {
  if (u == null) return null;
  final percent = (u['percent'] as num?)?.toInt();
  final text = switch (u['state']) {
    'sent' => u['silent'] == true ? l.updSentSilent : l.updSent,
    'downloading' =>
      percent == null ? l.updDownloadingNow : l.updDownloading(percent),
    'verifying' => l.updVerifying,
    'waiting' => l.updWaiting,
    'installing' => l.updInstalling,
    'failed' => l.updFailed,
    _ => null,
  };
  if (text == null) return null;
  return (
    text: text,
    percent: u['state'] == 'downloading' ? percent : null,
    failed: u['state'] == 'failed',
    detail: '${u['detail'] ?? ''}',
  );
}

/// Whether an agent update is under way: the agent saying how it's going
/// (and it hasn't failed), or, before it says anything, asked for here a
/// moment ago ([updating]). As the web's updateRunning.
bool updateRunning(Map<String, Object?>? update, {bool updating = false}) =>
    update != null ? update['state'] != 'failed' : updating;

/// What a computer's card does with its badge: update, or try again.
enum AgentBadgeAction { update, retry }

/// What a computer's card says while its agent is behind the server's, or
/// null when it isn't: an admin's Update Agent (or Update Failed: Try
/// Again), the update's progress, else Out of Date with who can update it.
/// [updating]: Update was pressed here a moment ago. The web console's
/// agentBadge (web/src/lib/updates.js) says the same; both tests run the
/// same cases (test/agent_update_test.dart, web tests/updates.test.mjs).
({String text, String? tip, AgentBadgeAction? action})? agentBadge(
  AppLocalizations l, {
  required String? agent,
  required bool online,
  Map<String, Object?>? update,
  String? viewer,
  String? version,
  bool admin = false,
  bool updating = false,
}) {
  if (agent != 'behind') return null;
  final u = updateStatus(l, update);
  // Try Again is an admin's (the server refuses anyone else's); others read
  // the failure.
  if (u != null && u.failed && admin) {
    return (
      text: l.computersUpdateFailedRetry,
      tip: l.computersUpdateRetryTip(u.detail).trim(),
      action: AgentBadgeAction.retry,
    );
  }
  if (u != null) return (text: u.text, tip: null, action: null);
  if (updating) {
    return (
      text: viewer != null
          ? l.computersUpdatingAfterSession
          : l.computersUpdating,
      tip: null,
      action: null,
    );
  }
  if (admin && online) {
    return (
      text: l.bulkUpdate,
      tip: version != null
          ? l.computersUpdateAgentFrom(version)
          : l.computersUpdateAgentTip,
      action: AgentBadgeAction.update,
    );
  }
  return (
    text: l.agentBehind,
    tip: online ? l.computersAdminCanUpdate : l.computersUpdateWhenOnline,
    action: null,
  );
}
