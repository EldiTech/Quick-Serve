import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../account/account.dart';
import '../common/clock.dart';
import '../order/chat_message.dart';
import '../order/order_record.dart';
import '../order/order_repository.dart';
import '../order/pickup.dart';
import '../theme/brand.dart';
import '../widgets/plate_loader.dart';

/// The chat on one order, between its customer and its store, seen from
/// [side]. Anyone on either side can write while the order is Payment
/// confirmed, Preparing or Ready for pickup; after that the messages stay
/// and the box to write in goes.
class OrderChatScreen extends StatefulWidget {
  const OrderChatScreen({super.key, required this.orderId, required this.side});

  final String orderId;
  final ChatSide side;

  @override
  State<OrderChatScreen> createState() => _OrderChatScreenState();
}

enum _SendState { sending, sent, notSent, closed }

/// A message written on this phone that the chat hasn't shown back yet.
class _Draft {
  _Draft(this.id, this.text);

  /// Kept for every try, so a try that got through isn't saved twice.
  final String id;
  final String text;
  var state = _SendState.sending;
}

class _OrderChatScreenState extends State<OrderChatScreen> {
  OrderRepository? _orders;
  StreamSubscription<OrderRecord?>? _orderListener;
  StreamSubscription<List<ChatMessage>>? _messageListener;

  OrderRecord? _order;
  List<ChatMessage>? _saved;
  var _failed = false;

  /// In the order they were written, until the chat shows each back.
  final _drafts = <_Draft>[];

  /// The message count last marked read: one mark per new message, even
  /// when a mark doesn't take (offline, refused), so marks never loop.
  int? _markedCount;

  final _text = TextEditingController();

  /// Marks wait while the app is in the background, and go when it's back.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _markIfDue);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orders = OrderScope.of(context);
    if (orders != _orders) {
      _orders = orders;
      _listen();
    }
  }

  @override
  void dispose() {
    unawaited(_orderListener?.cancel());
    unawaited(_messageListener?.cancel());
    _lifecycle.dispose();
    _text.dispose();
    super.dispose();
  }

  void _listen() {
    unawaited(_orderListener?.cancel());
    unawaited(_messageListener?.cancel());
    _orderListener = _orders!
        .watchOrder(widget.orderId)
        .listen(_heardOrder, onError: _heardError);
    _messageListener = _orders!
        .watchMessages(widget.orderId)
        .listen(_heardMessages, onError: _heardError);
  }

  void _retryLoad() {
    setState(() {
      _failed = false;
      _order = null;
      _saved = null;
    });
    _listen();
  }

  void _heardError(Object error) {
    debugPrint('Chat on order ${widget.orderId} failed to load: $error');
    if (mounted) setState(() => _failed = true);
  }

  void _heardOrder(OrderRecord? order) {
    if (order == null) {
      _heardError('no such order');
      return;
    }
    setState(() {
      _order = order;
      // A closed chat can't take what didn't go out: no "Tap to try again".
      if (!order.chatOpen) {
        for (final d in _drafts) {
          if (d.state == _SendState.notSent) d.state = _SendState.closed;
        }
      }
    });
    _markIfDue();
  }

  /// Marks the chat read if it has unread messages not marked yet, and the
  /// app is on screen (someone can see them).
  void _markIfDue() {
    final order = _order;
    final state = WidgetsBinding.instance.lifecycleState;
    final inView = state == null || state == AppLifecycleState.resumed;
    if (order == null || !inView) return;
    if (unreadFor(order, widget.side) > 0 && order.chatCount != _markedCount) {
      _markedCount = order.chatCount;
      unawaited(
        _orders!.markChatRead(widget.orderId, widget.side, order.chatCount),
      );
    }
  }

  void _heardMessages(List<ChatMessage> saved) {
    _readAloud(saved);
    final ids = {for (final m in saved) m.id};
    setState(() {
      _saved = saved;
      _drafts.removeWhere((d) => ids.contains(d.id));
    });
  }

  /// For screen readers: says each new message from the other side as it
  /// arrives, e.g. "Drip & Co: Almost ready". Not the ones already there
  /// when the chat opens, and not my own (their bubbles say how they went).
  void _readAloud(List<ChatMessage> saved) {
    final before = _saved;
    final order = _order;
    if (before == null || order == null) return;
    final known = {for (final m in before) m.id};
    for (final m in saved) {
      if (known.contains(m.id) || m.from == widget.side) continue;
      unawaited(
        SemanticsService.sendAnnouncement(
          View.of(context),
          '${chatPartner(order, widget.side)}: ${m.text}',
          Directionality.of(context),
        ),
      );
    }
  }

  void _send(String raw) {
    final text = chatText(raw);
    if (text == null) return;
    final draft = _Draft(_orders!.newMessageId(widget.orderId), text);
    setState(() => _drafts.add(draft));
    unawaited(_deliver(draft));
  }

  void _sendTyped() {
    final raw = _text.text;
    _text.clear();
    _send(raw);
  }

  void _tryAgain(_Draft draft) {
    setState(() => draft.state = _SendState.sending);
    unawaited(_deliver(draft));
  }

  Future<void> _deliver(_Draft draft) async {
    final uid = AccountScope.userOf(context)?.uid ?? '';
    _SendState result;
    try {
      await _orders!.sendMessage(
        widget.orderId,
        from: widget.side,
        uid: uid,
        id: draft.id,
        text: draft.text,
      );
      result = _SendState.sent;
    } on OrderException catch (e) {
      result = e.message == chatClosedMessage
          ? _SendState.closed
          : _SendState.notSent;
    } catch (e) {
      debugPrint('Chat message ${draft.id} failed: $e');
      result = _SendState.notSent;
    }
    // Refused because the chat closed while it was on its way (the rules
    // answer "not allowed" then, not "closed").
    if (result == _SendState.notSent && _order?.chatOpen == false) {
      result = _SendState.closed;
    }
    if (mounted) setState(() => draft.state = result);
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final saved = _saved;
    return Scaffold(
      appBar: AppBar(
        title: order == null || _failed
            ? const Text('Chat')
            : _Title(order: order, side: widget.side),
      ),
      body: _failed
          ? _Problem(onRetry: _retryLoad)
          : order == null || saved == null
          ? const WaitingState(text: 'Loading the chat…')
          : Column(
              children: [
                Expanded(
                  child: _Messages(
                    order: order,
                    side: widget.side,
                    saved: saved,
                    drafts: _drafts,
                    now: ClockScope.nowOf(context),
                    onTryAgain: _tryAgain,
                  ),
                ),
                if (order.chatOpen)
                  _Composer(
                    controller: _text,
                    quickReplies: widget.side == ChatSide.customer
                        ? customerQuickReplies
                        : storeQuickReplies,
                    onQuickReply: _send,
                    onSend: _sendTyped,
                  )
                else
                  _ClosedLine(closedChatLine(order.status)),
              ],
            ),
    );
  }
}

/// "Chat with Drip & Co", and under it the pickup code and where the order
/// is.
class _Title extends StatelessWidget {
  const _Title({required this.order, required this.side});

  final OrderRecord order;
  final ChatSide side;

  @override
  Widget build(BuildContext context) {
    final chip = side == ChatSide.customer
        ? order.customerChip
        : order.storeChip;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Chat with ${chatPartner(order, side)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Brand.text(19, weight: 900, color: Brand.navy),
        ),
        Text(
          '${order.code} · $chip',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Brand.text(13, weight: 700, color: Brand.slate),
        ),
      ],
    );
  }
}

/// The messages, newest at the bottom, then the ones still on their way.
class _Messages extends StatelessWidget {
  const _Messages({
    required this.order,
    required this.side,
    required this.saved,
    required this.drafts,
    required this.now,
    required this.onTryAgain,
  });

  final OrderRecord order;
  final ChatSide side;
  final List<ChatMessage> saved;
  final List<_Draft> drafts;
  final DateTime now;
  final void Function(_Draft) onTryAgain;

  @override
  Widget build(BuildContext context) {
    final partner = chatPartner(order, side);
    final error = Theme.of(context).colorScheme.error;
    final bubbles = <Widget>[
      for (final m in saved)
        _Bubble(
          key: ValueKey(m.id),
          text: m.text,
          mine: m.from == side,
          who: m.from == side ? 'You' : partner,
          note: switch (m.sentAt) {
            final at? => pickupShort(at, now),
            null => '',
          },
        ),
      for (final d in drafts)
        _Bubble(
          key: ValueKey(d.id),
          text: d.text,
          mine: true,
          who: 'You',
          note: switch (d.state) {
            _SendState.sending => sendingLabel,
            _SendState.sent => pickupShort(now, now),
            _SendState.notSent => chatNotSentMessage,
            _SendState.closed => chatClosedMessage,
          },
          noteColor: switch (d.state) {
            _SendState.notSent || _SendState.closed => error,
            _ => null,
          },
          onTap: d.state == _SendState.notSent ? () => onTryAgain(d) : null,
        ),
    ];
    if (bubbles.isEmpty) {
      // A closed chat with nothing in it: the line at the bottom says why,
      // and "write one below" would point at a box that isn't there.
      if (!order.chatOpen) return const SizedBox.expand();
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            chatEmptyText,
            textAlign: TextAlign.center,
            style: Brand.text(16, weight: 700, color: Brand.slate),
          ),
        ),
      );
    }
    return ListView.builder(
      // Newest at the bottom, where the eye and the thumb are, and the list
      // opens there.
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      itemCount: bubbles.length,
      itemBuilder: (context, i) => bubbles[bubbles.length - 1 - i],
    );
  }
}

/// One message: mine on the right in navy, theirs on the left in white,
/// with the time (or how sending went) underneath.
class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.text,
    required this.mine,
    required this.who,
    required this.note,
    this.noteColor,
    this.onTap,
  });

  final String text;
  final bool mine;

  /// Who wrote it, for screen readers: "You", or the other side's name.
  final String who;
  final String note;
  final Color? noteColor;

  /// Sends it again; only a message that didn't get through has one.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const round = Radius.circular(20);
    const tucked = Radius.circular(6);
    final maxWidth = math.min(MediaQuery.sizeOf(context).width * 0.78, 520.0);
    final body = Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: mine ? Brand.navy : Brand.paperLight,
            border: mine ? null : Border.all(color: Brand.mist),
            borderRadius: BorderRadius.only(
              topLeft: round,
              topRight: round,
              bottomLeft: mine ? round : tucked,
              bottomRight: mine ? tucked : round,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(
              text,
              style: Brand.text(
                16,
                weight: 600,
                color: mine ? Brand.paperLight : Brand.ink,
                height: 1.35,
              ),
            ),
          ),
        ),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onTap != null) ...[
                  Icon(Icons.refresh_rounded, size: 16, color: noteColor),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    note,
                    style: Brand.text(
                      12.5,
                      weight: noteColor == null ? 700 : 800,
                      color: noteColor ?? Brand.slate,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Semantics(
            container: true,
            button: onTap != null,
            onTap: onTap,
            label: '$who: $text. $note',
            excludeSemantics: true,
            child: onTap == null
                ? body
                : InkWell(
                    onTap: onTap,
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: body,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Quick replies, then the box to write in and Send.
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.quickReplies,
    required this.onQuickReply,
    required this.onSend,
  });

  final TextEditingController controller;
  final List<String> quickReplies;
  final ValueChanged<String> onQuickReply;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Brand.paperLight,
        border: Border(top: BorderSide(color: Brand.mist)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // The replies wrap onto a second line rather than run off the
              // edge: the store's longest one is the one it needs most.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final reply in quickReplies)
                        ActionChip(
                          label: Text(reply),
                          onPressed: () => onQuickReply(reply),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (context, value, _) {
                    final length = value.text.trim().length;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: controller,
                                minLines: 1,
                                maxLines: 4,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                decoration: const InputDecoration(
                                  hintText: 'Message',
                                  fillColor: Brand.paper,
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              tooltip: 'Send',
                              onPressed: chatText(value.text) == null
                                  ? null
                                  : onSend,
                              style: IconButton.styleFrom(
                                backgroundColor: Brand.navy,
                                foregroundColor: Brand.paperLight,
                                disabledBackgroundColor: Brand.paperDeep,
                                disabledForegroundColor: Brand.slate,
                                minimumSize: const Size.square(48),
                              ),
                              icon: const Icon(Icons.send_rounded),
                            ),
                          ],
                        ),
                        // Only near the limit; red once past it, when Send
                        // is off.
                        if (length > maxChatLength - 50)
                          Padding(
                            padding: const EdgeInsets.only(top: 4, right: 64),
                            child: Text(
                              '$length/$maxChatLength',
                              textAlign: TextAlign.end,
                              style: Brand.text(
                                12.5,
                                weight: 800,
                                color: length > maxChatLength
                                    ? error
                                    : Brand.slate,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Why nobody can write here any more, where the box to write in was.
class _ClosedLine extends StatelessWidget {
  const _ClosedLine(this.line);

  final String line;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Brand.skyLight,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        child: Row(
          children: [
            const Icon(
              Icons.lock_outline_rounded,
              size: 20,
              color: Brand.royal,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                line,
                style: Brand.text(15, weight: 800, color: Brand.navy),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Problem extends StatelessWidget {
  const _Problem({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            chatLoadErrorText,
            textAlign: TextAlign.center,
            style: Brand.text(16, weight: 700, color: Brand.slate),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}
