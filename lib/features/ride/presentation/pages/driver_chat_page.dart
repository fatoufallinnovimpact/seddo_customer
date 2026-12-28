import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/ride/data/models/chat_message_model.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/presentation/widgets/driver_avatar_widget.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/presentation/pages/in_app_call_page.dart';
import 'package:seddo/features/ride/presentation/widgets/realtime_status_indicator.dart';
import 'package:seddo/services/realtime_service.dart';


class DriverChatPage extends StatefulWidget {
  final DriverModel driver;
  final String? rideId;
  final RideService? rideService;
  final bool leaveRoomOnDispose;

  const DriverChatPage({
    super.key,
    required this.driver,
    this.rideId,
    this.rideService,
    this.leaveRoomOnDispose = false,
  });

  @override
  State<DriverChatPage> createState() => _DriverChatPageState();
}

class _DriverChatPageState extends State<DriverChatPage>
    with WidgetsBindingObserver {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<ChatMessageModel> _messages = [];
  Timer? _pollTimer;
  StreamSubscription<ChatMessageModel>? _realtimeChatSub;
  StreamSubscription<void>? _realtimeReconnectSub;
  late final RideService _rideService;
  bool _isLoading = true;

  String get _effectiveRideId =>
      widget.rideId ?? RideService.lastCreatedRideId ?? 'current';

  bool _matchesCurrentRide(String? incomingRideId) {
    if (incomingRideId == null || incomingRideId.isEmpty) return true;
    final current = _effectiveRideId;
    if (current.isEmpty || current == 'current') return true;
    return incomingRideId == current ||
        incomingRideId.endsWith(current) ||
        current.endsWith(incomingRideId);
  }

  static const List<String> _quickReplies = [
    'chat.quick_at_gate',
    'chat.quick_coming_1min',
    'chat.quick_pharmacy',
    'chat.quick_white_shirt',
    'chat.quick_waiting',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _rideService = widget.rideService ?? RideService();

    final bool isTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');

    // Chargement initial des messages par REST
    _fetchMessages();

    // Connexion temps réel WebSocket pour la réception instantanée des messages du chauffeur
    if (_effectiveRideId.isNotEmpty) {
      RealtimeService().connect();
      RealtimeService().joinRide(_effectiveRideId);

      _realtimeChatSub = RealtimeService().chatMessageStream.listen((msg) {
        if (!mounted || !_matchesCurrentRide(msg.rideId)) return;
        // 1. Déjà présent avec le même ID serveur
        if (_messages.any((m) => m.id == msg.id)) return;

        // 2. Remplacer un éventuel message optimiste local ('msg_...') confirmé par le serveur
        final optimisticIdx = _messages.indexWhere(
          (m) =>
              m.id.startsWith('msg_') &&
              m.text == msg.text &&
              m.sender == msg.sender,
        );
        if (optimisticIdx != -1) {
          setState(() {
            _messages[optimisticIdx] = msg;
            _messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
          });
          return;
        }

        // 3. Nouveau message temps réel (y compris si le chauffeur renvoie le même texte ex: "Ok")
        setState(() {
          _messages.add(msg);
          _messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
        });
        _scrollToBottom();
      });

      // Resynchronisation dès reconnexion WebSocket
      _realtimeReconnectSub = RealtimeService().onReconnect.listen((_) {
        if (mounted) {
          RealtimeService().joinRide(_effectiveRideId);
          _fetchMessages();
        }
      });
    }

    // Polling passif de secours uniquement si hors-ligne
    if (!isTest) {
      _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
        if (!RealtimeService().isConnected) {
          RealtimeService().connect();
          _fetchMessages();
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed &&
        mounted &&
        _effectiveRideId.isNotEmpty) {
      RealtimeService().connect();
      RealtimeService().joinRide(_effectiveRideId);
      _fetchMessages();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _realtimeChatSub?.cancel();
    _realtimeReconnectSub?.cancel();
    if (widget.leaveRoomOnDispose && _effectiveRideId.isNotEmpty) {
      RealtimeService().leaveRide(_effectiveRideId);
    }
    _pollTimer?.cancel();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _fetchMessages() async {
    try {
      final remoteMessages = await _rideService.getChatMessages(
        rideId: _effectiveRideId,
      );
      if (!mounted) return;

      if (remoteMessages.isNotEmpty) {
        final existingIds = _messages.map((m) => m.id).toSet();
        bool hasNew = false;
        for (final rMsg in remoteMessages) {
          if (!existingIds.contains(rMsg.id)) {
            final localIdx = _messages.indexWhere((m) =>
                m.text == rMsg.text &&
                m.id.startsWith('msg_'));
            if (localIdx != -1) {
              _messages[localIdx] = rMsg.copyWith(
                sender: _messages[localIdx].sender,
              );
            } else {
              _messages.add(rMsg);
            }
            hasNew = true;
          }
        }
        if (hasNew || _messages.isEmpty) {
          _messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
          setState(() {});
          _scrollToBottom();
        }
      }
    } catch (_) {
    } finally {
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final customerMsg = ChatMessageModel(
      id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
      sender: ChatSender.customer,
      text: trimmed,
      timestamp: DateTime.now(),
    );

    setState(() {
      _messages.add(customerMsg);
      _textController.clear();
    });
    _scrollToBottom();

    // Synchronize to backend API POST /v1/rides/{id}/messages with {"body": trimmed}
    await _rideService.sendChatMessage(
      rideId: _effectiveRideId,
      message: trimmed,
    );

    // Refresh immediately to confirm server state and any driver response
    if (mounted) {
      await _fetchMessages();
    }
  }

  Future<void> _makePhoneCall() async {
    await InAppCallPage.show(
      context,
      driver: widget.driver,
      rideId: widget.rideId ?? _effectiveRideId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: AppBar(
        backgroundColor: AppColors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_rounded,
            color: AppColors.textPrimary,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            // Driver Initials Avatar with Verified Status Dot
            Stack(
              children: [
                DriverAvatarWidget(
                  photoUrl: widget.driver.photoUrl,
                  rideId: widget.rideId ?? _effectiveRideId,
                  name: widget.driver.name,
                  size: 42,
                  backgroundColor: AppColors.avatarBeige,
                  initialsColor: AppColors.textPrimary,
                  rideService: _rideService,
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: AppColors.refundGreen,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.white, width: 2),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.driver.name,
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${widget.driver.carModel} · ${widget.driver.licensePlate}',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 12),
            width: 38,
            height: 38,
            decoration: const BoxDecoration(
              color: AppColors.surfaceGrey,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              icon: SvgPicture.asset(
                AppConstants.assetCallIcon,
                width: 18,
                height: 18,
                colorFilter: const ColorFilter.mode(
                  AppColors.primary,
                  BlendMode.srcIn,
                ),
              ),
              padding: EdgeInsets.zero,
              onPressed: _makePhoneCall,
            ),
          ),
        ],
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(
          children: [
            const Divider(height: 1, color: AppColors.cardBorder),
            const RealtimeStatusIndicator(),

            // Numéros masqués security notice banner
            Container(
              margin: const EdgeInsets.fromLTRB(
                AppConstants.spacingMd,
                AppConstants.spacingSm,
                AppConstants.spacingMd,
                AppConstants.spacingXs,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppConstants.spacingUnitLg,
                vertical: AppConstants.spacingUnit,
              ),
              decoration: BoxDecoration(
                color: AppColors.surfaceGrey,
                borderRadius: BorderRadius.circular(AppConstants.radiusMd),
                border: Border.all(
                  color: AppColors.grayBorderDivider,
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: const BoxDecoration(
                      color: AppColors.refundPillBg,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.shield_outlined,
                      color: AppColors.refundGreen,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: AppConstants.spacingSm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'chat.masked_numbers_title'.tr(),
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          'chat.masked_numbers_notice'.tr(),
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Messages List
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                        strokeWidth: 2.5,
                      ),
                    )
                  : _messages.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppConstants.spacingLg,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 56,
                                  height: 56,
                                  decoration: const BoxDecoration(
                                    color: AppColors.surfaceGrey,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    color: AppColors.textSecondary,
                                    size: 28,
                                  ),
                                ),
                                const SizedBox(height: AppConstants.spacingSm),
                                Text(
                                  'chat.empty_title'.tr(),
                                  style: GoogleFonts.inter(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: AppConstants.spacingXs),
                                Text(
                                  'chat.empty_subtitle'.tr(),
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppConstants.spacingMd,
                            vertical: 16,
                          ),
                          itemCount: _messages.length,
                          itemBuilder: (context, index) {
                  final msg = _messages[index];
                  final isCustomer = msg.sender == ChatSender.customer;

                  return Align(
                    alignment: isCustomer
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.75,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isCustomer
                            ? AppColors.primary
                            : AppColors.chatBubbleDriver,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(16),
                          topRight: const Radius.circular(16),
                          bottomLeft: Radius.circular(isCustomer ? 16 : 4),
                          bottomRight: Radius.circular(isCustomer ? 4 : 16),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: isCustomer
                            ? CrossAxisAlignment.end
                            : CrossAxisAlignment.start,
                        children: [
                          Text(
                            msg.text,
                            style: GoogleFonts.inter(
                              fontSize: 14.5,
                              color: isCustomer
                                  ? AppColors.white
                                  : AppColors.textPrimary,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                msg.formattedTime,
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: isCustomer
                                      ? AppColors.white80
                                      : AppColors.textSecondary,
                                ),
                              ),
                              if (isCustomer) ...[
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.done_all_rounded,
                                  size: 14,
                                  color: AppColors.white80,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

            // Quick Preset Replies Horizontal List
            Container(
              height: 40,
              margin: const EdgeInsets.only(bottom: 8),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppConstants.spacingMd,
                ),
                itemCount: _quickReplies.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final replyKey = _quickReplies[index];
                  return ActionChip(
                    label: Text(
                      replyKey.tr(),
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    backgroundColor: AppColors.surfaceGrey,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppConstants.radiusPill),
                      side: const BorderSide(color: AppColors.cardBorder),
                    ),
                    onPressed: () => _sendMessage(replyKey.tr()),
                  );
                },
              ),
            ),

            // Input Bar
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                decoration: const BoxDecoration(
                  color: AppColors.white,
                  border: Border(
                    top: BorderSide(color: AppColors.cardBorder),
                  ),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.camera_alt_outlined,
                        color: AppColors.textSecondary,
                        size: 23,
                      ),
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppColors.buttonBlack,
                            content: Text(
                              'chat.photo_soon'.tr(),
                              style: GoogleFonts.inter(color: AppColors.white),
                            ),
                          ),
                        );
                      },
                    ),
                    Expanded(
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceGrey,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: TextField(
                          controller: _textController,
                          style: GoogleFonts.inter(
                            fontSize: 14.5,
                            color: AppColors.textPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: 'chat.send_hint'.tr(args: [widget.driver.name]),
                            hintStyle: GoogleFonts.inter(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 12,
                            ),
                          ),
                          onSubmitted: _sendMessage,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        icon: const Icon(
                          Icons.send_rounded,
                          color: AppColors.white,
                          size: 20,
                        ),
                        onPressed: () => _sendMessage(_textController.text),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
