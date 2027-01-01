import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../models/business_catalog.dart';
import '../models/cart.dart';
import '../models/chat_message.dart';
import '../models/deal.dart';
import '../models/place_result.dart';
import '../models/place_section.dart';
import '../models/personal_memory.dart';
import '../models/remembered_place.dart';
import '../models/price_comparison.dart';
import '../models/web_offer.dart';
import '../models/professional.dart';
import '../models/professional_flow.dart';
import '../models/weather_info.dart';
import '../models/request_flow.dart';
import '../services/auth_store.dart';
import '../services/backend_warmup.dart';
import '../services/catalog_service.dart';
import '../services/compose_service.dart';
import '../services/deals_service.dart';
import '../services/diet.dart';
import '../services/impression_service.dart';
import '../services/intent_service.dart';
import '../services/llm_intent_service.dart';
import '../services/location_service.dart';
import '../services/memory_recall.dart';
import '../services/personal_memory_service.dart';
import '../services/personal_requests.dart';
import '../services/place_memory_service.dart';
import '../services/place_preference.dart';
import '../services/places_service.dart';
import '../services/professionals_service.dart';
import '../services/request_service.dart';
import '../services/search_gap_service.dart';
import '../services/session_memory_service.dart';
import '../services/visit_reminders.dart';
import '../models/customer_mood.dart';
import '../models/order_reply.dart';
import '../models/shown_shop.dart';
import '../utils/dialer.dart';
import '../models/voice_signals.dart';
import '../services/transcribe_service.dart';
import '../services/voice_recording_service.dart';
import '../services/weather_service.dart';
import '../services/web_offers_service.dart';
import '../theme/app_theme.dart';
import '../widgets/auth/account_sheet.dart';
import '../widgets/auth/auth_sheet.dart';
import '../widgets/chat_composer.dart';
import '../widgets/chat_header.dart';
import '../widgets/message_bubble.dart';
import '../widgets/price_comparison_card.dart';
import '../widgets/visit_check_card.dart';
import '../widgets/welcome_hero.dart';
import 'favorites_screen.dart';
import 'memory_screen.dart';
import '../models/customer_order.dart';
import '../services/chat_inbox.dart';
import '../services/order_watcher.dart';
import '../services/manual_cities.dart';
import '../utils/money.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final List<ChatMessage> _messages = [];
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final LocationService _locationService = LocationService();
  final PlacesService _placesService = PlacesService();
  final SessionMemoryService _sessionMemory = SessionMemoryService();
  final PlaceMemoryService _placeMemory = PlaceMemoryService();
  final PersonalMemoryService _personalMemory = PersonalMemoryService();
  final DealsService _dealsService = DealsService();
  final ImpressionService _impressionService = ImpressionService();
  final SearchGapService _searchGapService = SearchGapService();
  final CatalogService _catalogService = CatalogService();
  final WebOffersService _webOffersService = WebOffersService();
  final RequestService _requestService = RequestService();
  final TranscribeService _transcribeService = TranscribeService();
  final ProfessionalsService _professionalsService = ProfessionalsService();
  final WeatherService _weatherService = WeatherService();

  static final RegExp _homeMention = RegExp('بيتي|منزلي|البيت');

  Position? _cachedPosition;
  DateTime? _cachedPositionAt;

  /// موقع GPS أقدم من هذا يُعاد جلبه: العميل اللي تحرّك بالسيارة لحي ثاني
  /// كان يظل يشوف نتائج حول مكانه الأول طول ما الشاشة مفتوحة.
  static const Duration _positionStaleAfter = Duration(minutes: 5);

  /// مدينة اختارها العميل بنفسه لما ما كان GPS متاح — بديل يكفي للبحث بدل
  /// ما يوقف MIVO كله لأن الإذن مرفوض.
  ({double lat, double lng, String name})? _manualOrigin;

  bool _sending = false;

  /// يُرفع من أول سطر بالإرسال، قبل أي انتظار — [_sending] ما يتفعّل إلا
  /// بعد فحوصات فيها await، وضغطتين سريعتين كانتا تمرّان قبله وترسلان
  /// الرسالة مرتين.
  bool _sendClaimed = false;

  late final OrderWatcher _orderWatcher = OrderWatcher(
    onChange: _onOrderChanged,
    onOrders: (orders) => unawaited(_placeMemory.syncOrders(orders).then((_) => _checkVisits())),
  );

  /// حالة الجو المعروضة في شاشة الترحيب، و null قبل وصولها أو إذا تعذّرت.
  WeatherInfo? _weather;

  /// متى جُلبت آخر قراءة — نعيد الجلب عند العودة للتطبيق فقط إذا قدمت.
  /// بلا هذا كان كل تنقّل بين التطبيقات يصرف نداءً على قراءة ما تغيّرت.
  DateTime? _weatherFetchedAt;

  /// الجو ما يتغيّر أسرع من هذا، ومصدره نفسه يحدّث كل ١٠ دقائق تقريباً —
  /// وأي تكرار أسرع يرجع نفس البايتات على حساب بطارية المستخدم وباقته.
  static const Duration _weatherStaleAfter = Duration(minutes: 20);

  /// جارٍ تحويل مقطع صوتي إلى نص — يُعطّل المؤلّف كما يفعل [_sending]، لكنه
  /// حالة مستقلة عنه لأنه يسبق الإرسال ولا يضيف فقاعة للمحادثة.
  bool _transcribing = false;

  /// هل نزل المستخدم عن أعلى المحادثة؟ يفعّل ظل الترويسة فقط عند الحاجة.
  bool _headerElevated = false;

  /// قياسات آخر تسجيل صوتي، تنتظر إرسالها مع نص التحويل — تُستهلك مرة
  /// وحدة وتُصفّر، عشان رسالة مكتوبة بعدها ما ترث نبرة تسجيل قديم.
  VoiceSignals? _pendingVoice;

  /// حالة العميل بالرسالة الجاري الرد عليها — تُقرأ من رد المصنّف وتُمرّر
  /// لكل من يصوغ أو يعرض الرد. تُصفّر لـ[CustomerMood.neutral] مع كل رسالة
  /// جديدة: المزاج صفة الرسالة، لا صفة ثابتة بالمستخدم.
  CustomerMood _mood = CustomerMood.neutral;

  /// رسالة المستخدم الجاري تعديلها — نمسك الكائن نفسه لا موضعه، لأن الموضع
  /// يصير قديماً لو أُضيفت فقاعات وشريط التعديل مفتوح.
  ///
  /// التعديل لا يمسّ المحادثة إلا لحظة الإرسال: قبلها الرسالة القديمة وردها
  /// باقيان كما هما، فضغطة «تعديل» بالغلط ما تخسّر المستخدم شيئاً.
  ChatMessage? _editingMessage;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // نوقظ الخادم من أول لحظة (ومرة ثانية عند بدء الكتابة) عشان يكون صاحياً
    // وقت أول سؤال — وإلا تفشل مهلة التصنيف الذكي ويسقط الفهم للكلمات
    // المفتاحية. انظر [BackendWarmup].
    BackendWarmup.ping();
    _controller.addListener(BackendWarmup.ping);
    WidgetsBinding.instance.addObserver(this);
    ChatInbox.pending.addListener(_onInbox);
    VisitReminders.opened.addListener(_onReminderOpened);
    PlaceMemoryService.revision.addListener(_scheduleVisitCheck);
    SessionMemoryService.transcriptCleared.addListener(_onTranscriptCleared);
    _restoreConversation();
    _refreshWeather();
    _orderWatcher.watch();
    _checkVisits();
    // انفتح من الإشعار قبل ما توصل هالشاشة.
    if (VisitReminders.opened.value != null) _onReminderOpened();
    _scheduleVisitCheck();
  }

  /// السؤال بيطلع بوقته والتطبيق مفتوح كمان — وبالمتصفح ما في غيره.
  Timer? _visitTimer;

  Future<void> _scheduleVisitCheck() async {
    final next = (await _placeMemory.upcomingChecks()).firstOrNull;
    if (!mounted) return;
    _visitTimer?.cancel();
    _visitTimer = next == null ? null : Timer(next.due.difference(DateTime.now()), _onVisitDue);
  }

  Future<void> _onVisitDue() async {
    // والتطبيق بالخلفية الإشعار هو اللي بيسأل، والبطاقة بتستنى رجعته.
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) await _checkVisits();
    await _scheduleVisitCheck();
  }

  /// ضغط على «رحت على…؟»: المحادثة قدامه، وسؤال نفس المكان فوق حقل الكتابة.
  Future<void> _onReminderOpened() async {
    final placeId = VisitReminders.opened.value;
    if (placeId == null) return;
    VisitReminders.opened.value = null;
    final check = await _placeMemory.pendingCheck(prefer: placeId);
    if (!mounted || check == null) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _visitCheck = check);
  }

  void _onTranscriptCleared() {
    if (!mounted) return;
    // رد لسا بالطريق إله فقاعة بالقائمة: بنفضّيها أول ما يوصل.
    if (_sending) {
      _clearAfterReply = true;
      return;
    }
    setState(_forgetMessages);
  }

  bool _clearAfterReply = false;

  void _forgetMessages() {
    _messages.clear();
    _confirmWhenPicked.clear();
    _editingMessage = null;
    _restoredCount = 0;
  }

  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _undoNewChat;

  /// «محادثة جديدة» تحت المحادثة الراجعة. بتقدر ترجّعها، فما بنسأل قبلها.
  Future<void> _startNewChat() async {
    if (_sending) return;
    final old = [..._messages];
    final restored = _restoredCount;
    await _sessionMemory.clearTranscript();
    if (!mounted) return;
    _undoNewChat = ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('بدينا محادثة جديدة'),
      action: SnackBarAction(
        label: 'رجّع القديمة',
        onPressed: () {
          // بلّش كلام جديد: بطاقاته مربوطة بمواضعها، وما بصير نزيحها.
          if (!mounted || _messages.isNotEmpty) return;
          setState(() {
            _messages.insertAll(0, old);
            _restoredCount = restored;
          });
          unawaited(_saveTranscript());
        },
      ),
    ));
  }

  /// مكان ننتظر نسأل عنه «كيف كان؟» — [VisitCheckCard] فوق حقل الكتابة.
  ({RememberedPlace place, MemoryEvent event})? _visitCheck;

  /// عند فتح التطبيق والرجوع إله: هاي اللحظة اللي بيكون رجع فيها من المشوار.
  Future<void> _checkVisits() async {
    if (_visitCheck != null || _professionalCheck != null) return;
    final pending = await _placeMemory.pendingCheck();
    if (!mounted || _visitCheck != null || _professionalCheck != null) return;
    if (pending != null) {
      setState(() => _visitCheck = pending);
      unawaited(VisitReminders.dismiss(pending.place.id));
      return;
    }
    // سؤال واحد بالمرة، والمحلات أول.
    final professional = await _personalMemory.pendingProfessional(AuthStore.instance.customer?.id);
    if (!mounted || professional == null || _visitCheck != null) return;
    setState(() => _professionalCheck = professional);
  }

  /// صاحب مهنة بعتناله طلب، وصار وقت نسأل كيف كان شغله.
  RememberedProfessional? _professionalCheck;

  Future<void> _answerProfessionalCheck(VisitAnswer answer) async {
    final professional = _professionalCheck;
    if (professional == null) return;
    setState(() => _professionalCheck = null);
    await _personalMemory.answerProfessional(
      professional,
      liked: switch (answer) { VisitAnswer.liked => true, VisitAnswer.disliked => false, _ => null },
    );
    if (!mounted || answer == VisitAnswer.dismissed) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(answer == VisitAnswer.liked
          ? 'حلو 👌 قل لي «أبي نفس ${professional.professionLabel}» وأطلبه لك'
          : 'تمام، أتذكرها'),
      duration: const Duration(seconds: 3),
    ));
  }

  Future<void> _answerVisitCheck(VisitAnswer answer) async {
    final check = _visitCheck;
    if (check == null) return;
    setState(() => _visitCheck = null);
    unawaited(VisitReminders.dismiss(check.place.id));
    await _placeMemory.answerCheck(check.place.id, check.event, answer);
    if (!mounted) return;
    final name = check.place.name;
    final note = switch (answer) {
      VisitAnswer.liked => 'حلو 👌 أحط لك $name أول لما يكون قريب منك',
      VisitAnswer.disliked => 'فهمت عليك، أنزّل $name لتحت بالنتائج',
      VisitAnswer.didNotGo => 'تمام، ما أحسبها زيارة',
      VisitAnswer.dismissed => null,
    };
    if (note == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note), duration: const Duration(seconds: 3)));
  }

  /// رسالة جاية من شاشة ثانية («اطلب نفسه مرة ثانية») — تنرسل كأن العميل
  /// كتبها. ننتظر الإطار الجاي: الشاشات فوقنا لسا تنقفل.
  void _onInbox() {
    if (ChatInbox.pending.value == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _sending) return;
      final text = ChatInbox.take();
      if (text == null) return;
      _controller.text = text;
      _handleSend();
    });
  }

  /// المحل حرّك طلباً للعميل (أو انتهت مهلته): سطر بالمحادثة بدل ما يكتشفه
  /// العميل صدفة من «طلباتي».
  void _onOrderChanged(CustomerOrder order, CustomerOrder before) {
    final text = OrderWatcher.describe(order);
    if (text == null || !mounted) return;
    final offerElsewhere = order.status == OrderStatus.cancelled && order.lines.isNotEmpty;
    setState(() {
      _messages.add(ChatMessage(
        text: text,
        sender: MessageSender.bot,
        actionLabel: offerElsewhere ? 'إيه، دوّر لي' : null,
        onAction: offerElsewhere
            ? () {
                if (_sending) return;
                _controller.text = OrderWatcher.elsewhereText(order);
                _handleSend();
              }
            : null,
      ));
    });
    _scrollToBottom();
    unawaited(_saveTranscript());
  }

  /// يُعاد الجلب عند العودة من الخلفية لا بمؤقّت: المستخدم اللي يفتح MIVO بعد
  /// ساعات يستاهل قراءة جديدة، واللي تاركه مفتوح ما يستفيد من واحدة كل دقيقة.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshWeather();
      _orderWatcher.resume();
      _checkVisits();
    } else if (state == AppLifecycleState.paused) {
      _orderWatcher.pause();
      // النظام ممكن يسكّر التطبيق بالخلفية بلا ما يخبرنا.
      unawaited(_saveTranscript());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ChatInbox.pending.removeListener(_onInbox);
    VisitReminders.opened.removeListener(_onReminderOpened);
    PlaceMemoryService.revision.removeListener(_scheduleVisitCheck);
    SessionMemoryService.transcriptCleared.removeListener(_onTranscriptCleared);
    _visitTimer?.cancel();
    _orderWatcher.dispose();
    _scrollController.removeListener(_onScroll);
    _controller.removeListener(BackendWarmup.ping);
    _scrollController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onScroll() {
    final elevated = _scrollController.hasClients && _scrollController.offset > 4;
    if (elevated != _headerElevated) setState(() => _headerElevated = elevated);
  }

  /// يستعيد آخر محادثة محفوظة محلياً (إن وُجدت ولم تنقض صلاحيتها) بدل بدء
  /// محادثة جديدة كل مرة. عند عدم وجود محادثة تبقى القائمة فارغة فتظهر شاشة
  /// الترحيب [WelcomeHero] بدل فقاعة ترحيب نصية طويلة.
  Future<void> _restoreConversation() async {
    final restored = await _sessionMemory.loadTranscript();
    _transcriptLoaded = true;
    if (!mounted || restored.isEmpty) return;
    setState(() {
      _messages.insertAll(0, [for (final m in restored) _revive(m)]);
      _restoredCount = restored.length;
    });
    _scrollToBottom();
  }

  /// كم رسالة بأول القائمة رجعت من آخر مرة.
  int _restoredCount = 0;

  /// قبلها القائمة فاضية لأنها ما انقرأت لسا، مش لأنه ما في محادثة.
  bool _transcriptLoaded = false;

  /// الأزرار ما بتنحفظ، فبنربطها من جديد.
  ChatMessage _revive(ChatMessage m) => ChatMessage(
        text: m.text,
        sender: m.sender,
        timestamp: m.timestamp,
        onDeviceOnly: m.onDeviceOnly,
        places: m.places,
        placeSections: m.placeSections,
        understandingIntent: m.understandingIntent,
        pickReason: m.pickReason,
        privateNote: m.privateNote,
        again: m.again,
        actionLabel: m.again?.label,
        onAction: m.again == null ? null : () => _sendQuickReply(m.again!.text),
        onOrder: (m.places?.any((p) => p.isOurs) ?? false) ? _openCatalog : null,
      );

  Future<void> _saveTranscript() async {
    if (!_transcriptLoaded) return;
    if (_clearAfterReply && !_sending) {
      _clearAfterReply = false;
      if (mounted) setState(_forgetMessages);
    }
    await _sessionMemory.saveTranscript(_messages.where((m) => !m.isLoading && m.text.isNotEmpty).toList());
  }

  /// كلام أقدم من هيك بيضل معروض، بس ما بيفسّر رسالة جديدة: «الثاني» اليوم
  /// مش الثاني من نتائج مبارح.
  static const _contextFor = Duration(hours: 24);

  bool _isCurrent(ChatMessage m) => DateTime.now().difference(m.timestamp) < _contextFor;

  /// يجلب حالة الجو لموقع المستخدم بهدوء تام: بلا مؤشر تحميل وبلا رسالة خطأ،
  /// وبلا طلب إذن موقع من أجله وحده — إذا ما كان الموقع متاحاً أصلاً نتخطاه،
  /// لأن نافذة إذن تظهر بسبب اقتراح جو تُقرأ كتطفّل لا كخدمة.
  Future<void> _refreshWeather() async {
    final fetchedAt = _weatherFetchedAt;
    if (fetchedAt != null && DateTime.now().difference(fetchedAt) < _weatherStaleAfter) return;

    final position = _cachedPosition;
    if (position == null && !await _locationService.hasPermission()) return;

    try {
      final origin = position ?? await _getPosition();
      final weather = await _weatherService.fetch(lat: origin.latitude, lng: origin.longitude);
      if (!mounted || weather == null) return;
      setState(() {
        _weather = weather;
        _weatherFetchedAt = DateTime.now();
      });
    } catch (_) {
      // الموقع غير متاح أو فشل الجلب — الشاشة تظهر بلا بطاقة جو، وهذا كل شي.
    }
  }

  Future<Position> _getPosition() async {
    final cached = _cachedPosition;
    final at = _cachedPositionAt;
    if (cached != null && at != null && DateTime.now().difference(at) < _positionStaleAfter) return cached;
    try {
      final pos = await _locationService.getCurrentLocation();
      _cachedPosition = pos;
      _cachedPositionAt = DateTime.now();
      return pos;
    } on LocationException {
      // قراءة قديمة شوي أحسن من لا شي: الإذن ما انسحب، بس GPS تأخر.
      if (cached != null) return cached;
      rethrow;
    }
  }

  /// يحدد نقطة انطلاق البحث: يستخدم موقع "بيتي" المحفوظ إذا ذكره المستخدم
  /// وكان محفوظاً، وإلا يستخدم GPS الحالي (ويعرض حفظه كـ"بيتي" لاحقاً إذا
  /// كانت هذه أول مرة يذكر فيها بيته ولا يوجد موقع محفوظ).
  Future<({double lat, double lng, bool offerSaveHome})> _resolveOrigin(String text) async {
    try {
      return await _resolveGpsOrigin(text);
    } on LocationException {
      final manual = _manualOrigin;
      if (manual != null) return (lat: manual.lat, lng: manual.lng, offerSaveHome: false);
      rethrow;
    }
  }

  /// يعرض المدن ويرجع اللي اختارها العميل، ثم يعيد إرسال رسالته — بديل
  /// GPS لما يكون مرفوض أو مطفّي.
  Future<void> _pickCity(String retryText) async {
    final city = await showModalBottomSheet<({double lat, double lng, String name})>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('وين أنت؟', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            for (final c in ManualCities.saudi)
              ListTile(
                leading: const Icon(Icons.location_city_rounded),
                title: Text(c.name),
                onTap: () => Navigator.of(context).pop(c),
              ),
          ],
        ),
      ),
    );
    if (city == null || !mounted) return;
    setState(() => _manualOrigin = city);
    if (_sending) return;
    _controller.text = retryText;
    await _handleSend();
  }

  Future<({double lat, double lng, bool offerSaveHome})> _resolveGpsOrigin(String text) async {
    if (_homeMention.hasMatch(text)) {
      final home = await _sessionMemory.getSpot(SavedSpot.home);
      if (home?.point case final point?) return (lat: point.lat, lng: point.lng, offerSaveHome: false);
      final position = await _getPosition();
      return (lat: position.latitude, lng: position.longitude, offerSaveHome: home == null);
    }
    if (searchesNearWork(text)) {
      final work = await _sessionMemory.getSpot(SavedSpot.work);
      if (work?.point case final point?) return (lat: point.lat, lng: point.lng, offerSaveHome: false);
    }
    final position = await _getPosition();
    return (lat: position.latitude, lng: position.longitude, offerSaveHome: false);
  }

  /// يبني آخر رسائل المحادثة كسياق للتصنيف عبر LLM، لدعم الاستكمالات مثل
  /// "بس أبعد شوي" بدل معاملة كل رسالة بمعزل عمّا سبقها.
  ///
  /// نص بطاقات الطلب وأصحاب المهن داخل: كان يُحذف، فيشوف الخادم سؤالين ورا
  /// بعض بلا جواب بينهم. [ChatMessage.onDeviceOnly] وحده ما بيطلع من الجهاز.
  List<Map<String, String>> _buildHistory() {
    final relevant = _messages.where((m) => !m.isLoading && m.text.isNotEmpty && !m.onDeviceOnly && _isCurrent(m)).toList();
    final recent = relevant.length > _maxHistory ? relevant.sublist(relevant.length - _maxHistory) : relevant;
    return recent
        .map((m) => {
              'role': m.sender == MessageSender.user ? 'user' : 'assistant',
              // الخادم يقصّ لنفس الطول؛ القص هنا يوفّر الحجم على الشبكة فقط.
              'content': m.text.length > _maxHistoryChars ? m.text.substring(0, _maxHistoryChars) : m.text,
            })
        .toList();
  }

  static const _maxHistoryChars = 300;

  /// سقف الخادم ٢٠: أكثر منها بيرجّع 400.
  static const _maxHistory = 20;

  /// أقصى عدد عناصر يقبله الخادم بـ lastResults. أكثر منه كان يرجّع 400،
  /// والتطبيق يقرأ أي رد غير 200 كعطل ويسقط لأضعف قاموس محلي.
  static const _maxLastResults = 30;

  /// يبحث عن آخر رسالة عرضت نتائج فعلية (أماكن أو عروض) بترتيبها المعروض
  /// للمستخدم، لدعم إشارات مثل "الثاني" أو "مثله بس أرخص". يُحسب من ترتيب
  /// [_messages] نفسه (ثابت وقت إنشاء الفقاعات) لا من ترتيب اكتمال الجلب
  /// الشبكي (متزامن وغير محدّد الترتيب عند تعدد النوايا في رسالة واحدة).
  ({String label, List<PlaceResult>? places, List<Deal>? deals})? _findLastShown() {
    for (var i = _messages.length - 1; i >= 0; i--) {
      final m = _messages[i];
      if (!_isCurrent(m)) return null;
      if (m.places != null && m.places!.isNotEmpty) {
        return (label: m.understandingIntent?.label ?? '', places: m.places, deals: null);
      }
      if (m.deals != null && m.deals!.isNotEmpty) {
        return (label: 'العروض', places: null, deals: m.deals);
      }
    }
    return null;
  }

  /// يبني نسخة مختصرة (رقم + اسم فقط) من آخر نتائج معروضة لإرسالها مع طلب
  /// التصنيف عبر LLM — يكفي المصنّف لحل إشارات ترتيبية دون كشف بيانات كاملة.
  Map<String, dynamic>? _buildLastResultsPayload() {
    final last = _findLastShown();
    if (last == null) return null;
    final count = last.places?.length ?? last.deals!.length;
    final items = [
      for (var j = 0; j < count && j < _maxLastResults; j++)
        {'position': j + 1, 'name': last.places != null ? last.places![j].name : last.deals![j].placeName}
    ];
    return {'label': last.label, 'items': items};
  }

  /// السلة المفتوحة الحين (آخر بطاقة طلب ما انرسلت وفيها أصناف)، كما هي
  /// بالبطاقة — بما فيها تعديلات أزرار + و− اللي ما تظهر بنص المحادثة. بدونها
  /// "شيل البيبسي" كانت تُفهم من آخر رسائل مكتوبة بس.
  Map<String, dynamic>? _buildBasketPayload() {
    for (var i = _messages.length - 1; i >= 0; i--) {
      final flow = _messages[i].requestFlow;
      if (flow == null) continue;
      if (flow.stage == RequestFlowStage.submitted || flow.cart.isEmpty) return null;
      return {
        'placeName': flow.catalog.businessName,
        'items': [
          for (final line in flow.cart.lines.where((l) => l.label.trim().isNotEmpty).take(30))
            {'name': line.label.length > 80 ? line.label.substring(0, 80) : line.label, 'quantity': line.quantity.clamp(1, 99)}
        ],
      };
    }
    return null;
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// يحل إشارة لعنصر محدد من آخر نتائج معروضة (مثل "الثاني") من الذاكرة
  /// المحلية مباشرة — بدون بحث شبكي جديد، فيحافظ على بيانات النتيجة الأصلية
  /// (السعر/التقييم/المصدر) كما هي بدل المجازفة بإعادة بحث بالاسم قد يُرجع
  /// نسخة مختلفة (مصدرها OSM لا MIVO) لنفس المكان. يرجع null إذا لم يعد
  /// الترتيب المطلوب موجوداً (تغيّرت القائمة)، فيعامل الطلب كبحث عادي.
  Future<ChatMessage?> _resolveReferencedMessage(
    String text,
    QueryIntent intent,
    int position,
    ({double lat, double lng, bool offerSaveHome}) origin,
  ) async {
    final last = _findLastShown();
    final lastPlaces = last?.places;
    final lastDeals = last?.deals;
    final place = (lastPlaces != null && position <= lastPlaces.length) ? lastPlaces[position - 1] : null;
    final deal = (lastDeals != null && position <= lastDeals.length) ? lastDeals[position - 1] : null;
    if (place == null && deal == null) return null;

    final composedReply = await ComposeService.composeReply(
      message: text,
      intentKind: place != null ? 'place' : 'deals',
      intentLabel: intent.label,
      rank: 'nearest',
      items: place != null
          ? [
              {
                'name': place.name,
                if (place.distanceMeters != null) 'distanceMeters': place.distanceMeters,
                if (place.priceLevel != null) 'priceLevel': place.priceLevel,
                if (place.rating != null) 'rating': place.rating,
                if (place.ratingCount != null) 'ratingCount': place.ratingCount,
                if (place.isOpenNow != null) 'openNow': place.isOpenNow,
              }
            ]
          : [
              {
                'name': deal!.placeName,
                'dealLabel': deal.typeLabel,
                if (deal.distanceMeters != null) 'distanceMeters': deal.distanceMeters,
              }
            ],
      truncated: false,
      history: _buildHistory(),
      lat: origin.lat,
      lng: origin.lng,
    );

    return ChatMessage(
      text: composedReply ?? 'هذي تفاصيل ${intent.label} رقم $position:',
      sender: MessageSender.bot,
      places: place != null ? [place] : null,
      deals: deal != null ? [deal] : null,
      understandingIntent: intent,
      onOrder: place != null ? _openCatalog : null,
      onQuickReply: _sendQuickReply,
    );
  }

  /// يحل نية واحدة (مكان أو عروض أو صاحب مهنة) إلى رسالة رد جاهزة، مع عزل
  /// الأخطاء داخل النية نفسها (فشل نية واحدة من عدة نوايا في نفس الرسالة لا
  /// يوقف البقية).
  ///
  /// [index] هو موضع فقاعة التحميل التي ستُستبدل بهذي الرسالة — تحتاجه نتائج
  /// أصحاب المهن وحدها، لأن أزرارها تعدّل حالة نفس الرسالة لاحقاً (اختيار ثم
  /// تأكيد)، فلازم تعرف موضعها. لا يصح استنتاجه من [_messages.length] وقت
  /// الحل: الفقاعة موجودة أصلاً في القائمة، وقد تكون معها فقاعات نوايا أخرى
  /// من نفس الرسالة تُحل بالتوازي.
  /// نية واحدة → رسالتها، مع مسار "الإشارة لنتيجة سابقة" قبل البحث الشبكي.
  ///
  /// إشارة لعنصر محدد من آخر نتائج (مثل "الثاني") تُحل من الذاكرة المحلية
  /// أولاً بدون بحث شبكي جديد؛ إن لم تعد قابلة للحل (تغيّرت القائمة) نسقط
  /// تلقائياً لمسار البحث العادي.
  Future<ChatMessage> _resolveOne(
    String text,
    QueryIntent intent,
    ({double lat, double lng, bool offerSaveHome}) origin,
    bool usedFallback,
    int index,
  ) async {
    // الطلب والاتصال يستخدمان الرقم ليعرفا أي محل، لا ليعرضاه من جديد —
    // يحلّه [_resolveOrderMessage] و[_resolveCallMessage] بنفسيهما.
    final referencedPosition = intent.referencedPosition;
    if (referencedPosition != null && intent.kind != IntentKind.order && intent.kind != IntentKind.call) {
      final message = await _resolveReferencedMessage(text, intent, referencedPosition, origin);
      if (message != null) return message;
    }
    final message = await _resolveIntentMessage(text, intent, origin, usedFallback, index);
    return _withDietReminder(message, intent, text);
  }

  /// تذكير الحساسية والنظام تحت نتائج محلات الأكل، من الجهاز وحده.
  Future<ChatMessage> _withDietReminder(ChatMessage message, QueryIntent intent, String text) async {
    if (intent.kind != IntentKind.place || !foodCategories.contains(intent.slug) || (message.places?.isEmpty ?? true)) {
      return message;
    }
    final diet = (await _personalMemory.load()).diet;
    final reminder = dietReminder(diet);
    if (reminder == null) return message;
    // «نباتي» كلمة بحث بتطلع من الجهاز، فما بنضيفها إلا لما يضغط هو.
    final kind = diet.where((d) => d.kind == DietKind.diet).firstOrNull;
    final offer = kind != null && intent.slug == 'restaurant' && !text.contains(kind.label) && message.actionLabel == null;
    return message.copyWith(
      privateNote: reminder,
      actionLabel: offer ? 'دوّر لي على مطعم ${kind.label}' : null,
      onAction: offer ? () => _sendQuickReply('أقرب مطعم ${kind.label}') : null,
    );
  }

  /// يسقط النوايا المكررة حرفياً من رسالة واحدة.
  ///
  /// المصنّف أحياناً يرجّع نفس الطلب مرتين لما يتكرر بالجملة ("أبي مطعم
  /// وأبي مطعم") — تنفيذها مرتين بحثان مدفوعان لنفس الجواب بالضبط. أما
  /// اختلاف المعيار (أقرب/أرخص) فليس تكراراً: هو طلبان فعلاً، ولكل واحد
  /// جوابه.
  static List<QueryIntent> _dedupeIntents(List<QueryIntent> intents) {
    final seen = <String>{};
    return [
      for (final i in intents)
        if (seen.add([
          i.kind.name,
          i.slug ?? '',
          i.label,
          i.rank.name,
          i.brandHint ?? '',
          i.keyword ?? '',
          i.area ?? '',
          '${i.conditions}',
          i.profession ?? '',
          i.placeName ?? '',
          i.referencedPosition?.toString() ?? '',
        ].join('|')))
          i,
    ];
  }

  /// يدمج ردود عدة نوايا أماكن بفقاعة واحدة ذات مقاطع مسمّاة.
  ///
  /// كل نية تبقى ببحثها الخاص عمداً: الخادم يرجّع **صفوفاً مختلفة** لا
  /// ترتيباً مختلفاً — "الأقرب" استعلام ‎$near بحد ٨، و"الأرخص" استعلام
  /// ‎$geoWithin على النطاق كله ثم فرز بالسعر — فإعادة فرز نتيجة "الأقرب"
  /// محلياً تعطي "أرخص الثمانية الأقرب"، وهذا جواب ثانٍ غير اللي انطلب.
  ChatMessage _mergePlaceMessages(List<QueryIntent> intents, List<ChatMessage> messages) {
    final sections = <PlaceSection>[];
    for (var i = 0; i < intents.length; i++) {
      final places = messages[i].places ?? const <PlaceResult>[];
      sections.add(PlaceSection(
        intent: intents[i],
        places: places,
        emptyNote: places.isEmpty ? messages[i].text : null,
        pickReason: messages[i].pickReason,
      ));
    }

    // القائمة المسطّحة بلا تكرار: عليها تعتمد الإشارة لنتيجة سابقة
    // ("الثاني")، ونفس المحل قد يطلع بمقطعين (الأقرب والأرخص معاً).
    final flat = <PlaceResult>[];
    final seen = <String>{};
    for (final section in sections) {
      for (final place in section.places) {
        if (seen.add(place.osmId)) flat.add(place);
      }
    }

    final withResults = sections.where((s) => !s.isEmpty).length;
    final lead = withResults == 0
        ? 'ما لقيت لك ولا وحدة منها قريبة الحين 😕'
        : withResults == sections.length
            ? 'لقيت لك اللي طلبته 👌'
            : 'لقيت لك جزء من طلبك 👌';

    final withOrder = messages.firstWhere((m) => m.onOrder != null, orElse: () => messages.first);
    final withQuickReply = messages.firstWhere((m) => m.onQuickReply != null, orElse: () => messages.first);

    return ChatMessage(
      text: lead,
      sender: MessageSender.bot,
      places: flat.isEmpty ? null : flat,
      placeSections: sections,
      privateNote: messages.map((m) => m.privateNote).whereType<String>().firstOrNull,
      understandingIntent: intents.first,
      onOrder: withOrder.onOrder,
      onQuickReply: withQuickReply.onQuickReply,
    );
  }

  Future<ChatMessage> _resolveIntentMessage(
    String text,
    QueryIntent intent,
    ({double lat, double lng, bool offerSaveHome}) origin,
    bool usedFallback,
    int index,
  ) async {
    if (intent.kind == IntentKind.professional) {
      return _resolveProfessionalMessage(text, intent, origin, index);
    }

    if (intent.kind == IntentKind.order) {
      return _resolveOrderMessage(intent, origin, index);
    }

    if (intent.kind == IntentKind.call) {
      return _resolveCallMessage(intent, origin);
    }

    if (intent.kind == IntentKind.compare) {
      return _resolveCompareMessage(intent, origin, index);
    }

    if (intent.kind == IntentKind.deals) {
      // عروض الإنترنت تنطلب بالتوازي مع عروض MIVO، ولا تؤخّرها ولا تُفشلها —
      // [WebOffersService] ما يرمي، أسوأ حالاته قائمة فاضية.
      final webFuture = _webOffersService.fetchDeals(lat: origin.lat, lng: origin.lng, topic: intent.label);
      try {
        final deals = await _dealsService.fetchNearby(lat: origin.lat, lng: origin.lng);
        final webOffers = await webFuture;
        if (deals.isEmpty) {
          if (webOffers.isNotEmpty) {
            return ChatMessage(
              text: 'ما فيه عروض من المحلات المسجّلة عندنا قريبة منك الحين، بس لقيت لك هذي على الإنترنت 👇 '
                  'وإذا تبي تطلب شي من محل قريب، قل لي وش تبي وأجهّزه لك.',
              sender: MessageSender.bot,
              webOffers: webOffers,
            );
          }
          return ChatMessage(text: 'ما لقيت عروض قريبة منك الحين 😕', sender: MessageSender.bot);
        }
        unawaited(_impressionService.trackItems(
          deals.map((d) => ImpressionItem(businessId: d.placeId, dealId: d.id)).toList(),
        ));
        final composedReply = await ComposeService.composeReply(
          message: text,
          intentKind: 'deals',
          intentLabel: intent.label,
          rank: 'nearest',
          mood: _mood,
          items: deals
              .map((d) => {
                    'name': d.placeName,
                    'dealLabel': d.typeLabel,
                    if (d.distanceMeters != null) 'distanceMeters': d.distanceMeters,
                  })
              .toList(),
          truncated: false,
          history: _buildHistory(),
          lat: _mood.allowsWeatherLine ? origin.lat : null,
          lng: _mood.allowsWeatherLine ? origin.lng : null,
        );
        return ChatMessage(
          text: composedReply ?? 'هذي أقرب العروض المتوفرة لك:',
          sender: MessageSender.bot,
          deals: deals,
          webOffers: webOffers.isEmpty ? null : webOffers,
        );
      } catch (e) {
        // عروض MIVO ما وصلت، بس عروض الإنترنت جواب بحد ذاتها.
        final webOffers = await webFuture;
        if (webOffers.isNotEmpty) {
          return ChatMessage(
            text: 'ما قدرت أجيب عروض المحلات المسجّلة عندنا الحين، بس لقيت لك هذي على الإنترنت 👇',
            sender: MessageSender.bot,
            webOffers: webOffers,
          );
        }
        return ChatMessage(
          text: e is DealsException ? e.message : 'ما قدرت أجيب العروض الحين 😕',
          sender: MessageSender.bot,
        );
      }
    }

    try {
      var places = await _placesService.search(
        userLat: origin.lat,
        userLng: origin.lng,
        cheapest: intent.wantsCheapest,
        openNow: intent.rank == RankMode.openNow,
        bestRated: intent.rank == RankMode.bestRated,
        brandHint: intent.brandHint,
        categorySlug: intent.slug,
        // للفئات الحرة ("other") الـslug وسم إنجليزي (wedding_hall) لا فئة
        // ثابتة — الاسم العربي ("قاعة أفراح") هو نص البحث الصحيح، والخادم
        // يمرره لـGoogle Text Search. الفئات الثابتة لها نوع Google خاص فما
        // تحتاجه.
        label: intent.slug == null || IntentService.byCategorySlug(intent.slug!) == null ? intent.label : null,
        keyword: intent.keyword,
        area: intent.area,
        conditions: intent.conditions,
      );

      if (places.isEmpty) {
        // إشارة استقطاب: لا يوجد نشاط تجاري من هذه الفئة في قاعدتنا بهذه
        // المنطقة. فقط للفئات الثابتة (categorySlug) — لا معنى لتتبّع نص حر.
        if (intent.slug != null) {
          unawaited(_searchGapService.track(categorySlug: intent.slug!, lat: origin.lat, lng: origin.lng));
        }
        return ChatMessage(
          text: _nothingFound(intent),
          sender: MessageSender.bot,
        );
      }

      final widened = _widenedNote(intent, places);

      // «مطعم ما جربته» و«غير اللي رحت عليه امبارح»: الخادم ما بيعرف وين
      // راح، فالاستثناء هون.
      final memory = await _placeMemory.getAll();
      final excluded = excludedByRequest(text, memory);
      String? personalNote;
      if (excluded != null) {
        final fresh = places.where((p) => !excluded.contains(p.osmId)).toList();
        if (fresh.isEmpty) {
          personalNote = 'كل اللي لقيته قريب منك جربته قبل 😄 بس هذي هي:';
        } else {
          places = fresh;
        }
      }

      // نتتبّع الظهور فقط للأماكن التي وصلت من rico-backend (osmId عندها
      // معرّف Business حقيقي) — نتائج Overpass الاحتياطية لا يقابلها سجل
      // نشاط تجاري فعلي في قاعدتنا فلا معنى لتتبّعها.
      final ricoPlaceIds = places.where((p) => p.isOurs).map((p) => p.osmId).toList();
      if (ricoPlaceIds.isNotEmpty) {
        unawaited(_impressionService.track(ricoPlaceIds));
      }

      final rankStr = switch (intent.rank) {
        RankMode.cheapest => 'cheapest',
        RankMode.openNow => 'open_now',
        RankMode.bestRated => 'best_rated',
        RankMode.nearest => 'nearest',
      };

      // المستعجل يشوف وحدة والمتردد يشوف أكثر — نفس البحث ونفس النتائج،
      // بس عرضٌ يناسب وقت صاحبه. انظر [CustomerMood.placeLimit].
      final limit = _mood.placeLimit;
      // المستعجل بيشوف وحدة، فالأقرب أهم من المفضّل — بس اللي ما عجبه ينزل.
      final ranking = rankByExperience(places, memory, intent: intent, promote: limit == null);
      final ranked = ranking.places;
      final shown = limit == null ? ranked : ranked.take(limit).toList();
      personalNote ??= ranking.note;

      // الصياغة تاخذ الترتيب الأصلي: لو وصلها المفضّل أول لقالت عنه «الأقرب».
      final toCompose = places.where(shown.contains).toList();

      final composedReply = await ComposeService.composeReply(
        message: text,
        intentKind: 'place',
        intentLabel: intent.label,
        rank: rankStr,
        mood: _mood,
        items: toCompose
            .take(5)
            .map((p) => {
                  'name': p.name,
                  if (p.distanceMeters != null) 'distanceMeters': p.distanceMeters,
                  if (p.priceLevel != null) 'priceLevel': p.priceLevel,
                  if (p.rating != null) 'rating': p.rating,
                  if (p.ratingCount != null) 'ratingCount': p.ratingCount,
                  if (p.isOpenNow != null) 'openNow': p.isOpenNow,
                })
            .toList(),
        truncated: places.length > shown.length || shown.length > 5,
        history: _buildHistory(),
        // بلا موقع = بلا سطر جو. نمنعه من المصدر بدل ما نعتمد على التزام
        // النموذج بتعليمة «لا تذكر الجو» وهو مستعجل.
        lat: _mood.allowsWeatherLine ? origin.lat : null,
        lng: _mood.allowsWeatherLine ? origin.lng : null,
      );

      // نميّز بين ترتيب حقيقي فعلاً (وصل من الخادم ومعه بيانات سعر/تقييم)
      // وبين رجوع Overpass الاحتياطي (بلا هذه البيانات) — حتى لا نوهم
      // المستخدم بترتيب حقيقي غير موجود فعلياً.
      var introText = composedReply;

      if (introText == null) {
        introText = 'هذي أقرب ${intent.label} لموقعك:';

        if (intent.wantsCheapest) {
          introText = places.first.priceLevel != null
              ? 'رتّبت لك ${intent.label} من الأرخص للأغلى حسب الأسعار الفعلية:'
              : 'رتّبت لك أقرب ${intent.label} (الأقرب غالباً أوفر لأنك توفّر وقت ومشوار):';
        } else if (intent.rank == RankMode.bestRated) {
          introText = places.first.rating != null
              ? 'رتّبت لك ${intent.label} من الأعلى تقييماً:'
              : 'هذي أقرب ${intent.label} لموقعك (ما فيه بيانات تقييم كافية للحين):';
        }

        if (intent.rank == RankMode.openNow) {
          // ما ندّعي إنها كلها مفتوحة إلا إذا كل نتيجة فعلاً مؤكدة مفتوحة —
          // النتائج اللي ما عندنا عنها بيانات دوام تبقى "ما قدرت أتأكد".
          final allConfirmedOpen = places.every((p) => p.isOpenNow == true);
          final someConfirmedOpen = places.any((p) => p.isOpenNow == true);
          introText = allConfirmedOpen
              ? 'هذي أقرب ${intent.label} المفتوحة الحين:'
              : someConfirmedOpen
                  ? 'هذي أقرب ${intent.label}، والمفتوح منها مؤشر عليه:'
                  : 'ما قدرت أتأكد من مواعيد الدوام بالضبط، بس هذي أقرب ${intent.label}:';
        }
      }

      if (widened != null) introText = '$widened\n$introText';
      if (personalNote != null) introText += '\n$personalNote';

      if (usedFallback) {
        introText += '\n(ما قدرت أتأكد من نوع طلبك بالضبط، صحّح لي إذا ما كان هذا قصدك 🙂)';
      }

      return ChatMessage(
        text: introText,
        sender: MessageSender.bot,
        places: shown,
        pickReason: ranking.pickReason,
        understandingIntent: intent,
        onOrder: _openCatalog,
        onQuickReply: _mood.showsQuickReplyChips ? _sendQuickReply : null,
      );
    } on PlacesException catch (e) {
      return ChatMessage(text: e.message, sender: MessageSender.bot);
    } catch (_) {
      return ChatMessage(text: 'صار خطأ غير متوقع، حاول مرة ثانية 😕', sender: MessageSender.bot);
    }
  }

  /// الخادم وسّع البحث لحاله، فاللي وصل بيكون أبعد من «قريب» كله.
  String? _widenedNote(QueryIntent intent, List<PlaceResult> places) {
    if (intent.area != null || intent.conditions.maxDistanceMeters != null) return null;
    final byDistance = places.where((p) => p.distanceMeters != null).toList()
      ..sort((a, b) => a.distanceMeters!.compareTo(b.distanceMeters!));
    if (byDistance.isEmpty || byDistance.first.distanceMeters! <= PlacesService.nearbyMeters) return null;
    return 'ما لقيت ${intent.displayLabel} قريب، فوسّعت البحث. أقرب شي على ${byDistance.first.distanceLabel}.';
  }

  /// بيسمّي اللي دوّرنا عليه بشروطه، لأن أول إشي بيقدر يعمله إنه يخفف منها.
  String _nothingFound(QueryIntent intent) {
    final conditions = intent.conditions.phrases;
    if (conditions.isNotEmpty) {
      return 'ما لقيت ${intent.displayLabel} ${intent.conditions} 😕 '
          '${conditions.length == 1 ? 'جرّب بلا هالشرط' : 'خفّف واحد من هالشروط'} وأدوّر لك مرة ثانية.';
    }
    return intent.area != null
        ? 'ما لقيت ${intent.displayLabel} الحين 😕 جرّب حي قريب منه أو نوع ثاني.'
        : 'ما لقيت ${intent.displayLabel} حتى بعد ما وسّعت البحث 😕 جرّب نوع ثاني أو قل لي وش تبي بالضبط.';
  }

  /// يحل نية "أقرب صاحب مهنة" إلى رسالة فيها قائمة أشخاص قابلة للاختيار.
  ///
  /// لا مسار احتياطي خارجي هنا بعكس الأماكن: أصحاب المهن كلهم مسجّلون عندنا
  /// بأنفسهم، فما فيه Google ولا OSM يكمّل النقص — قائمة فارغة معناها فعلاً
  /// ما فيه أحد سجّل هالمهنة بالمنطقة بعد، وهذي حالة متوقعة نقولها صراحة
  /// بدل ما نعرض بديلاً غير مطلوب.
  Future<ChatMessage> _resolveProfessionalMessage(
    String text,
    QueryIntent intent,
    ({double lat, double lng, bool offerSaveHome}) origin,
    int index,
  ) async {
    final profession = intent.profession;
    if (profession == null) {
      return ChatMessage(text: 'ما فهمت أي مهنة تقصد بالضبط 🤔 قل لي المهنة مثل «دهان» أو «كهربائي».', sender: MessageSender.bot);
    }

    try {
      final professionals = await _professionalsService.search(
        lat: origin.lat,
        lng: origin.lng,
        profession: profession,
      );

      if (professionals.isEmpty) {
        return ChatMessage(
          text: 'ما لقيت ${intent.label} مسجّل قريب منك الحين 😕 إذا تعرف واحد، قل له يضيف مهنته من حسابه بالتطبيق.',
          sender: MessageSender.bot,
        );
      }

      // الحالة اللي هالميزة موجودة عشانها: واحد فوق تسريب مياه ما يتصفّح
      // قائمة — نحط الأقرب جاهزاً للتأكيد، فيصير بينه وبين اتصال فعلي ضغطة
      // وحدة. القائمة كاملة تبقى داخل التدفّق فزر الرجوع يشتغل عادي.
      final rushed = _mood.wantsItShort;

      final composedReply = await ComposeService.composeReply(
        message: text,
        intentKind: 'professional',
        intentLabel: intent.label,
        rank: 'nearest',
        mood: _mood,
        items: professionals
            .take(rushed ? 1 : 5)
            .map((p) => {
                  'name': p.name,
                  'professionLabel': p.professionLabel,
                  'distanceMeters': p.distanceMeters,
                })
            .toList(),
        truncated: professionals.length > (rushed ? 1 : 5),
        history: _buildHistory(),
        lat: _mood.allowsWeatherLine ? origin.lat : null,
        lng: _mood.allowsWeatherLine ? origin.lng : null,
      );

      return _professionalsMessage(
        text: composedReply ?? 'هذي أقرب ${intent.label} لك:',
        intent: intent,
        professionals: professionals,
        selected: rushed ? professionals.first : null,
        origin: origin,
        index: index,
      );
    } on ProfessionalsException catch (e) {
      return ChatMessage(text: e.message, sender: MessageSender.bot);
    } catch (_) {
      return ChatMessage(text: 'ما قدرت أدوّر على ${intent.label} الحين 😕', sender: MessageSender.bot);
    }
  }

  /// قائمة أصحاب مهنة، أو بطاقة تأكيد جاهزة إذا [selected] معروف.
  ChatMessage _professionalsMessage({
    required String text,
    required QueryIntent intent,
    required List<Professional> professionals,
    required Professional? selected,
    required ({double lat, double lng, bool offerSaveHome}) origin,
    required int index,
  }) =>
      ChatMessage(
        text: text,
        sender: MessageSender.bot,
        understandingIntent: intent,
        professionalFlow: ProfessionalFlow(
          professionals: professionals,
          stage: selected == null ? ProfessionalFlowStage.browsing : ProfessionalFlowStage.confirming,
          selected: selected,
        ),
        onSelectProfessional: (professional) => _selectProfessional(index, professional),
        onConfirmProfessionalRequest: (note) => _confirmProfessionalRequest(index, note, origin),
        onProfessionalRequestLogin: () => _signInThenSendProfessionalRequest(index, origin),
        onCancelProfessionalSelection: () => _cancelProfessionalSelection(index),
        onQuickReply: _mood.showsQuickReplyChips ? _sendQuickReply : null,
      );

  void _selectProfessional(int index, Professional professional) {
    final flow = _professionalFlowAt(index);
    if (flow == null) return;
    setState(() {
      _messages[index] = _messages[index].copyWith(
        professionalFlow: flow.copyWith(
          stage: ProfessionalFlowStage.confirming,
          selected: professional,
          clearError: true,
        ),
      );
    });
    _scrollToBottom();
  }

  void _cancelProfessionalSelection(int index) {
    final flow = _professionalFlowAt(index);
    if (flow == null) return;
    setState(() {
      _messages[index] = _messages[index].copyWith(
        professionalFlow: flow.copyWith(
          stage: ProfessionalFlowStage.browsing,
          clearSelection: true,
          clearError: true,
        ),
      );
    });
  }

  /// يفتح ورقة الدخول من داخل بطاقة الطلب ويكمل الإرسال تلقائياً — نفس منطق
  /// [_signInThenConfirm] لطلبات الأنشطة التجارية.
  Future<void> _signInThenSendProfessionalRequest(
    int index,
    ({double lat, double lng, bool offerSaveHome}) origin,
  ) async {
    final signedIn = await showAuthSheet(
      context,
      reason: 'سجّل دخولك عشان يوصله اسمك ورقمك ويقدر يتصل فيك.',
    );
    if (!mounted || !signedIn) return;
    await _confirmProfessionalRequest(index, null, origin);
  }

  Future<void> _confirmProfessionalRequest(
    int index,
    String? note,
    ({double lat, double lng, bool offerSaveHome}) origin,
  ) async {
    final flow = _professionalFlowAt(index);
    final selected = flow?.selected;
    if (flow == null || selected == null) return;

    // حارس أخير: البطاقة تعرض زر الدخول للزائر أصلاً، لكن الجلسة قد تنتهي
    // بين فتح البطاقة والضغط على "أكّد".
    final token = AuthStore.instance.token;
    if (token == null) {
      await _signInThenSendProfessionalRequest(index, origin);
      return;
    }

    setState(() {
      _messages[index] = _messages[index].copyWith(
        professionalFlow: flow.copyWith(
          stage: ProfessionalFlowStage.submitting,
          note: note,
          clearError: true,
        ),
      );
    });

    try {
      await _professionalsService.submitRequest(
        professionalId: selected.id,
        token: token,
        note: note,
        lat: origin.lat,
        lng: origin.lng,
      );
      if (AuthStore.instance.customer case final customer?) {
        unawaited(_personalMemory.rememberProfessional(RememberedProfessional(
          customerId: customer.id,
          id: selected.id,
          name: selected.name,
          profession: selected.profession,
          professionLabel: selected.professionLabel,
          job: note == null || note.trim().isEmpty ? null : note.trim(),
          at: DateTime.now(),
        )));
      }
      if (!mounted) return;
      _updateProfessionalFlow(index, (f) => f.copyWith(stage: ProfessionalFlowStage.submitted));
    } on ProfessionalsException catch (e) {
      if (!mounted) return;
      _updateProfessionalFlow(
        index,
        (f) => f.copyWith(stage: ProfessionalFlowStage.confirming, errorMessage: e.message),
      );
    } catch (_) {
      if (!mounted) return;
      _updateProfessionalFlow(
        index,
        (f) => f.copyWith(
          stage: ProfessionalFlowStage.confirming,
          errorMessage: 'ما قدرت أرسل طلبك الحين، حاول مرة ثانية.',
        ),
      );
    } finally {
      _scrollToBottom();
    }
  }

  /// التدفّق يُقرأ من [_messages] عند كل استخدام لا يُحتفظ به: الرسالة تُستبدل
  /// بنسخة جديدة مع كل تغيّر حالة، فنسخة قديمة محفوظة تكتب فوق ما بعدها.
  ProfessionalFlow? _professionalFlowAt(int index) {
    if (index >= _messages.length) return null;
    return _messages[index].professionalFlow;
  }

  void _updateProfessionalFlow(int index, ProfessionalFlow Function(ProfessionalFlow) update) {
    final flow = _professionalFlowAt(index);
    if (flow == null) return;
    setState(() => _messages[index] = _messages[index].copyWith(professionalFlow: update(flow)));
  }

  /// يفتح تعديل رسالة مستخدم سابقة: نصها ينزل في حقل الكتابة ويظهر شريط
  /// «تعديل رسالتك» فوقه. الحذف الفعلي مؤجّل للإرسال (انظر [_handleSend]).
  void _beginEditMessage(ChatMessage message) {
    if (_sending || _transcribing) return;
    setState(() => _editingMessage = message);
    _controller.text = message.text;
    _controller.selection = TextSelection.collapsed(offset: message.text.length);
  }

  /// يتراجع عن التعديل ويرجّع الحقل فاضياً — المحادثة أصلاً ما تغيّرت.
  void _cancelEditMessage() {
    if (_editingMessage == null) return;
    setState(() => _editingMessage = null);
    _controller.clear();
  }

  Future<void> _handleSend() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending || _sendClaimed) return;
    _sendClaimed = true;
    _undoNewChat?.close();
    _undoNewChat = null;
    try {
      await _send(text);
    } finally {
      _sendClaimed = false;
    }
  }

  Future<void> _send(String text) async {

    // تعديل رسالة سابقة: نرمي الرسالة القديمة وكل ما تفرّع عنها، ثم نكمل
    // بالمسار الطبيعي — فالنص المعدّل يمر بنفس التصنيف والبحث ويدخل نفس
    // سياق [_buildHistory]، بدل ترقيع الرد القديم مكانه. الرد الملغى هو
    // جواب سؤال ما عاد موجوداً، وتركه يخلّي MIVO يناقض نفسه بنفس الشاشة.
    final editing = _editingMessage;
    if (editing != null) {
      final index = _messages.indexOf(editing);
      setState(() {
        _editingMessage = null;
        if (index != -1) {
          _messages.removeRange(index, _messages.length);
          _restoredCount = min(_restoredCount, index);
          // محلات عُرضت بعد الرسالة المعدّلة راحت معها، وتأكيدها المؤجّل كذلك.
          _confirmWhenPicked.removeWhere((i) => i >= index);
        }
      });
    }

    // «أكّد الطلب» أمرٌ للسلّة المفتوحة، جوابه نفس ضغطة زر التأكيد — لا
    // تصنيف ولا بحث. كان المصنّف يعامله كطلب جديد، فيبقى المستخدم مضطراً
    // يرجع للبطاقة ويضغط الزر بنفسه.
    // و"تمام"/"نعم" وحدها تأكيدٌ كذلك، لكن فقط حين يكون آخر رد لـMIVO سلّةً
    // قال تحتها «راجعه وأكّده» — في أي مكان ثاني هي موافقة على كلام، لا طلب.
    if (IntentService.isConfirmCommand(text) || (IntentService.isBareYes(text) && _lastReplyAwaitsConfirm())) {
      await _confirmFromChat(text);
      return;
    }

    // سؤال عن الجو يُجاب من القراءة المحفوظة مباشرة: بلا تصنيف ولا بحث ولا
    // انتظار خادم. كان MIVO يرد عليه بـ«ما أقدر أساعدك في هذي» وهو يعرف
    // الجواب فعلاً — [IntentService.isWeatherQuestion] يتكفّل بألا تُلتقط
    // رسالة فيها طلب مكان (مثل «الجو حار أبغى كافيه») على أنها سؤال جو.
    if (IntentService.isWeatherQuestion(text)) {
      await _answerWeatherQuestion(text);
      return;
    }

    // كلام عن أذية النفس يُجاب محلياً قبل أي نداء للخادم. كان هذا الفحص
    // يعمل فقط لما يفشل المصنّف، فإذا تجاوز الخادم حدّ الاستخدام وكانت
    // الصيغة ما تطابق النمط المحلي القديم ("بدي موت؟")، وصل لإنسان بهذي
    // الحالة رد «ما فهمتك». رد الأمان ما يستاهل يعتمد على شبكة ولا حدّ.
    final distress = IntentService.distressReply(text, lastCategorySlug: await _sessionMemory.getLastCategorySlug());
    if (distress != null) {
      _answerLocally(text, distress);
      return;
    }

    // السؤال فوق حقل الكتابة: ممكن يجاوبه كتابة («كان زاكي»). وأي كلام ثاني
    // يعني مش مهتم يجاوب، فما نضل نعرضه عليه.
    if (_visitCheck != null) {
      final answer = parseVisitAnswer(text);
      await _answerVisitCheck(answer ?? VisitAnswer.dismissed);
      if (!mounted) return;
      if (answer != null) {
        _controller.clear();
        return;
      }
    } else if (_professionalCheck != null) {
      final answer = parseVisitAnswer(text);
      await _answerProfessionalCheck(answer ?? VisitAnswer.dismissed);
      if (!mounted) return;
      if (answer != null) {
        _controller.clear();
        return;
      }
    }

    // «ما باكل…» و«المعتاد» والملاحظات والبيت والشغل: كلها من الجهاز.
    if (await _answerPersonal(text) || !mounted) return;

    // «شو اسم المخبز اللي رحت عليه؟» جوابه على الجهاز، والمصنّف ما يعرفه.
    final memory = parseMemoryRequest(text);
    if (memory != null && await _answerFromMemory(text, memory)) return;

    // "اطلب لي … وأكّد الطلب": التأكيد يُقرأ من نص العميل نفسه، والمصنّف
    // ينقل الطلب بس — السلّة تتأكّد لحالها لما تجهز (انظر [_autoConfirm]).
    final confirmWhenReady = IntentService.asksToConfirm(text);

    // القياسات تُستهلك هنا لا في [_handleRecorded]: بين التحويل والإرسال
    // يقدر المستخدم يعدّل النص أو يكتب غيره، فالنبرة تتبع الرسالة اللي
    // انبعثت فعلاً، ورسالة مكتوبة بعدها تنطلق بلا نبرة.
    final voice = _pendingVoice;
    _pendingVoice = null;

    // يُبنى السياق قبل إضافة فقاعة المستخدم: بعدها يصير آخر سطر بالسجل هو
    // الرسالة نفسها، والخادم يضيفها مرة ثانية — فيشوفها النموذج مكررة،
    // ويحسبها القاموس "الرسالة السابقة" ("من البيك" بعد "من وين؟" تصير
    // بحث بدل طلب).
    final history = _buildHistory();
    final lastResults = _buildLastResultsPayload();
    final basket = _buildBasketPayload();

    setState(() {
      _messages.add(ChatMessage(text: text, sender: MessageSender.user));
      _messages.add(ChatMessage(text: 'MIVO يدوّر لك الحين…', sender: MessageSender.bot, isLoading: true));
      _sending = true;
      _mood = CustomerMood.neutral;
    });
    _controller.clear();
    _scrollToBottom();

    try {
      final classification = await LlmIntentService.classify(
        text,
        history: history,
        lastResults: lastResults,
        basket: basket,
        voice: voice,
      );

      // يُقرأ قبل أي تفرّع: حتى الرد خارج الموضوع (شكوى مثلاً) يستاهل
      // يوصل بطول يناسب حالة صاحبه.
      if (classification != null) _mood = classification.mood;

      if (classification != null && classification.isOffTopic) {
        setState(() {
          _messages.removeLast(); // إزالة رسالة "يبحث..."
          _messages.add(ChatMessage(
            text: classification.reply ??
                'أنا MIVO، أساعدك تلقى أقرب مطعم أو كافيه أو صيدلية وغيرها 😊 جرّب تسألني مثل «أقرب مطعم».',
            sender: MessageSender.bot,
          ));
        });
        return;
      }

      final lastCategorySlug = await _sessionMemory.getLastCategorySlug();
      var intents = classification?.toQueryIntents() ?? const <QueryIntent>[];
      final usedFallback = classification == null || intents.isEmpty;
      if (intents.isEmpty) {
        // مصنّف الـLLM فشل أو ما رجّع أي نية (غالباً بسبب Cold start/شبكة
        // بطيئة) — قبل التخمين المحلي بفئة، افحص إذا كانت الرسالة أصلاً
        // تحية/شكر/دردشة عامة بلا أي إشارة لمكان أو عروض. بدون هالفحص كانت
        // رسالة متل "هلا" ترجع بحث "مطعم" افتراضياً بدل رد بتحية طبيعية.
        if (!IntentService.hasSearchSignal(text, lastCategorySlug: lastCategorySlug)) {
          final offTopicReply = IntentService.detectOffTopicReply(text);
          if (offTopicReply != null) {
            setState(() {
              _messages.removeLast(); // إزالة رسالة "MIVO يدوّر لك الحين…"
              _messages.add(ChatMessage(text: offTopicReply, sender: MessageSender.bot));
            });
            return;
          }
        }
        intents = IntentService.parseMulti(text, lastCategorySlug: lastCategorySlug);
      }

      // لا مصنّف LLM ولا مطابقة محلية ولا نمط دردشة معروف: ما فهمنا الرسالة.
      // كان [IntentService.parse] يرجع "مطعم" كافتراضي صامت بهذي الحالة، فأي
      // سؤال غير مفهوم يُجاب ببحث عن مطاعم قريبة. طلب التوضيح أصدق.
      if (intents.isEmpty) {
        setState(() {
          _messages.removeLast(); // إزالة رسالة "MIVO يدوّر لك الحين…"
          _messages.add(ChatMessage(text: IntentService.clarifyReply(text), sender: MessageSender.bot));
        });
        return;
      }

      final origin = await _resolveOrigin(text);

      intents = _dedupeIntents(await _aroundSavedSpot(text, intents));

      // خانات العرض: كل خانة = فقاعة واحدة.
      //
      // نوايا الأماكن كلها تجتمع بخانة وحدة: المستخدم كتبها برسالة وحدة
      // ("أقرب مطعم وأرخص مطعم") فيردّها رد واحد بمقاطع مسمّاة، بدل فقاعتين
      // متطابقتي الشكل يصعب ربط كل وحدة بطلبها. وما عداها — العروض وأصحاب
      // المهن والطلبات — يبقى كل واحد بفقاعته، لأن كل واحد منها تدفّق
      // تفاعلي قائم بذاته (سلّة، اختيار صاحب مهنة) ما ينضم لغيره.
      final slots = <List<QueryIntent>>[];
      List<QueryIntent>? placeSlot;
      for (final intent in intents) {
        if (intent.kind == IntentKind.place) {
          if (placeSlot == null) {
            placeSlot = [intent];
            slots.add(placeSlot);
          } else {
            placeSlot.add(intent);
          }
        } else {
          slots.add([intent]);
        }
      }

      // نستبدل رسالة "يبحث..." الواحدة بفقاعة تحميل واحدة لكل خانة، بنفس
      // الترتيب، ثم نملأ كل وحدة بمجرد جاهزيتها (بالتوازي، دون انتظار بعضها
      // البعض).
      final placeholders = [
        for (final slot in slots)
          ChatMessage(
            text: slot.length > 1
                ? 'أدوّر على ${slot.map((i) => i.label).toSet().join(' و')}…'
                : switch (slot.first.kind) {
                    IntentKind.deals => 'أشوف العروض القريبة…',
                    IntentKind.professional => 'أدوّر لك على أقرب ${slot.first.label}…',
                    IntentKind.place => 'أدوّر على ${slot.first.label}…',
                    IntentKind.order => 'أجهّز طلبك من ${slot.first.placeName ?? slot.first.label}…',
                    IntentKind.call => 'أدوّر على رقم ${slot.first.placeName ?? slot.first.label}…',
                    IntentKind.compare => 'أقارن لك أسعار ${slot.first.label}…',
                  },
            sender: MessageSender.bot,
            isLoading: true,
            understandingIntent: slot.first,
          ),
      ];

      setState(() {
        _messages.removeLast(); // إزالة رسالة "يبحث..." الأولية
        _messages.addAll(placeholders);
      });
      final startIndex = _messages.length - placeholders.length;
      _scrollToBottom();

      final futures = <Future<void>>[];
      for (var i = 0; i < slots.length; i++) {
        final index = startIndex + i;
        final slot = slots[i];
        // كل نوايا الخانة تُحلّ بنفس الـindex عمداً: ردود النتيجة (فتح
        // السلّة مثلاً) تستبدل فقاعتها بمكانها، وفقاعة الخانة واحدة مهما
        // كان عدد نواياها.
        final resolveFuture = slot.length > 1
            ? Future.wait([for (final intent in slot) _resolveOne(text, intent, origin, usedFallback, index)])
                .then((messages) => _mergePlaceMessages(slot, messages))
            : _resolveOne(text, slot.first, origin, usedFallback, index);
        futures.add(
          resolveFuture.then((message) {
            if (!mounted) return;
            setState(() => _messages[index] = message);
            _scrollToBottom();
          }),
        );
      }
      await Future.wait(futures);

      if (confirmWhenReady) {
        for (var i = 0; i < slots.length; i++) {
          if (slots[i].first.kind != IntentKind.order) continue;
          final index = startIndex + i;
          // ما سمّى محلاً فعرضنا عليه محلات: التأكيد ينتظر اختياره.
          if (_messages[index].shopOptions?.isNotEmpty ?? false) {
            _confirmWhenPicked.add(index);
          } else {
            await _autoConfirm(index);
          }
        }
      }

      for (final intent in intents) {
        if (intent.kind == IntentKind.place && intent.slug != null) {
          await _sessionMemory.saveLastCategorySlug(intent.slug!);
          break;
        }
      }

      if (origin.offerSaveHome && mounted) {
        setState(() {
          _messages.add(ChatMessage(
            text: 'تبي أحفظ موقعك الحالي كـ«بيتي» عشان أستخدمه في طلباتك الجاية؟',
            sender: MessageSender.bot,
            actionLabel: 'احفظ موقعي كبيتي',
            onAction: () async {
              await _sessionMemory.saveSpot(SavedSpot.home, lat: origin.lat, lng: origin.lng);
              if (!mounted) return;
              setState(() {
                _messages.add(ChatMessage(
                  text: 'تمام ✅ حفظت موقعك كـ«بيتي».',
                  sender: MessageSender.bot,
                ));
              });
              _scrollToBottom();
            },
          ));
        });
      }
    } on LocationException catch (e) {
      // فشل تحديد نقطة الانطلاق نفسها (قبل إنشاء فقاعات النوايا) — يوقف
      // الرد كاملاً لأن كل النوايا تعتمد على الموقع. البديل اللي ما يحتاج
      // إعدادات: يختار مدينته ونكمل البحث منها.
      setState(() {
        _messages.removeLast();
        _messages.add(ChatMessage(
          text: '${e.message}\nأو اختر مدينتك وأدوّر لك منها 👇',
          sender: MessageSender.bot,
          actionLabel: 'اختر مدينتك',
          onAction: () => _pickCity(text),
        ));
      });
    } catch (e) {
      setState(() {
        _messages.removeLast();
        _messages.add(ChatMessage(
          text: 'صار خطأ ما كنت متوقعه، حاول مرة ثانية 😕',
          sender: MessageSender.bot,
        ));
      });
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollToBottom();
      }
      unawaited(_saveTranscript());
    }
  }

  /// يرد على سؤال الجو من القراءة المحفوظة، ويضيف سطر الاقتراح إن وُجد —
  /// فيصير الرد جواباً ودعوة لخطوة تالية بدل معلومة معلّقة.
  /// يضيف رسالة المستخدم ورد MIVO معاً بلا تصنيف ولا بحث — للردود اللي
  /// يعرفها التطبيق بنفسه ولا يحتاج فيها الخادم.
  void _answerLocally(String text, String reply) {
    setState(() {
      _messages.add(ChatMessage(text: text, sender: MessageSender.user));
      _messages.add(ChatMessage(text: reply, sender: MessageSender.bot));
      _sending = false;
    });
    _controller.clear();
    _scrollToBottom();
    unawaited(_saveTranscript());
  }

  /// محل ظهر بنتائج هالمحادثة، بمعرّفه — بطاقته كاملة (عنوان ورقم وموقع).
  PlaceResult? _shownPlace(String id) {
    for (final message in _messages.reversed) {
      for (final place in message.places ?? const <PlaceResult>[]) {
        if (place.osmId == id) return place;
      }
    }
    return null;
  }

  /// يجاوب من ذاكرة الأماكن. يرجع false إذا طلع الكلام مش عن الذاكرة، فتكمل
  /// الرسالة للمصنّف كأن شي ما صار.
  Future<bool> _answerFromMemory(String text, MemoryRequest request) async {
    switch (request) {
      case RecallQuestion():
        await _recall(text, request);
        return true;

      case VisitStatement():
        return _rememberVisit(text, request);

      case ForgetEverything():
        _showExchange(
          text,
          'تبي أمسح كل اللي أتذكره عنك؟ الأماكن والملاحظات ووش ما تاكل وبيتك وشغلك وأصحاب المهن، ومحادثتنا كمان. '
          'ما أقدر أرجّعها بعدين. طلباتك تبقى بـ«طلباتي».',
          actionLabel: 'إيه، امسحها',
          onAction: () async {
            await clearEverythingRemembered();
            if (mounted) _showBotNote('تمام، مسحتها كلها ✅');
          },
        );
        return true;

      case ForgetPlace():
        final places = placesNamed(await _placeMemory.getAll(), request.terms);
        // أكثر من محل بنفس الاسم: ما نمسح واحد بالتخمين.
        if (places.isEmpty) return false;
        if (places.length > 1) {
          _showExchange(text, 'أتذكر أكثر من محل بهالاسم: ${places.map((p) => p.name).join('، ')}. قل لي الاسم كامل.');
          return true;
        }
        await _placeMemory.forget(places.single.id);
        if (mounted) _showExchange(text, 'تمام، نسيت ${places.single.name} ✅');
        return true;
    }
  }

  Future<void> _recall(String text, RecallQuestion question) async {
    final loading = ChatMessage(text: 'خلني أتذكر…', sender: MessageSender.bot, isLoading: true);
    setState(() {
      _messages.add(ChatMessage(text: text, sender: MessageSender.user));
      _messages.add(loading);
      _sending = true;
    });
    _controller.clear();
    _scrollToBottom();

    var reply = ChatMessage(text: 'ما قدرت أتذكر الحين 😕 حاول مرة ثانية.', sender: MessageSender.bot);
    try {
      await _refreshRememberedOrders();
      reply = _recallMessage(question, answerFromMemory(question, await _placeMemory.getAll()));
    } finally {
      if (mounted) {
        setState(() {
          // الفقاعة نفسها لا آخر وحدة: خبر عن طلب ممكن ينزل تحتها وإحنا ننتظر.
          final at = _messages.indexOf(loading);
          if (at != -1) _messages[at] = reply;
          _sending = false;
        });
        _scrollToBottom();
        unawaited(_saveTranscript());
      }
    }
  }

  /// طلب من جهاز ثاني أو انلغى قبل شوي: نحدّث قبل ما نجاوب، وبلا شبكة اللي
  /// على الجهاز بيكفي.
  Future<void> _refreshRememberedOrders() async {
    final token = AuthStore.instance.token;
    if (token == null) return;
    try {
      final orders = await _requestService.fetchMyOrders(token).timeout(const Duration(seconds: 4));
      if (AuthStore.instance.token == token) await _placeMemory.syncOrders(orders);
    } catch (_) {}
  }

  /// كلام العميل عن نفسه. يرجع false إذا الرسالة لازم تكمل للمصنّف.
  Future<bool> _answerPersonal(String text) async {
    if (parseDietStatement(text) case final statement?) {
      final removed = statement.forget ? await _personalMemory.removeDiet(statement.facts) : const <DietFact>[];
      if (!statement.forget) await _personalMemory.addDiet(statement.facts);
      if (!mounted) return true;
      // معها طلب: انحفظت، والتذكير بيطلع تحت النتيجة.
      if (!statement.whole) return false;
      final said = dietSummary(statement.facts);
      _showExchange(
        text,
        !statement.forget
            ? 'تمام ✅ أتذكر إن $said. أذكّرك فيها لما تطلب أكل، ومحفوظة على جوالك بس.'
            : removed.isEmpty
                ? 'تمام 👌 ما كنت حافظ شي عنها أصلاً.'
                : 'تمام ✅ شلتها من ذاكرتي.',
        actionLabel: statement.forget ? null : 'لا، انساها',
        onAction: statement.forget
            ? null
            : () async {
                await _personalMemory.removeDiet(statement.facts);
                if (mounted) _showBotNote('نسيتها 👌');
              },
        onDeviceOnly: true,
      );
      return true;
    }

    if (parseUsualRequest(text) case final request?) return _orderUsual(text, request);

    if (parseSpotStatement(text) case final statement?) {
      await _saveSpot(text, statement);
      return true;
    }
    if (searchesNearWork(text) && await _sessionMemory.getSpot(SavedSpot.work) == null) {
      if (!mounted) return true;
      _showExchange(
        text,
        'للحين ما أعرف وين شغلك 🏢 إذا إنت هناك الحين اضغط الزر وأكمّل بحثك، وإلا قل لي منطقته مثل «شغلي بالعليا».',
        actionLabel: 'أنا بالشغل الحين، احفظه',
        onAction: () async {
          if (_sending) return;
          if (await _saveCurrentLocationAs(SavedSpot.work) && mounted) _sendQuickReply(text);
        },
      );
      return true;
    }

    if (parseProfessionalRecall(text) case final recall?) {
      await _recallProfessional(text, recall);
      return true;
    }

    if (asksWhatIsRemembered(text)) {
      _showExchange(
        text,
        'كل اللي أتذكره عنك بمكان واحد، وتقدر تعدّله أو تمسحه 👇',
        actionLabel: 'افتح ذاكرتي',
        onAction: _openMemory,
      );
      return true;
    }

    if (parseNoteStatement(text) case final note?) return _saveNote(text, note);
    return false;
  }

  void _openMemory() =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MemoryScreen()));

  /// «اطلبلي المعتاد»: نفس أصناف طلبه المتكرر، بسلّة جاهزة للتأكيد.
  Future<bool> _orderUsual(String text, UsualRequest request) async {
    final loading = ChatMessage(text: 'أجهّز طلبك المعتاد…', sender: MessageSender.bot, isLoading: true);
    setState(() {
      _messages.add(ChatMessage(text: text, sender: MessageSender.user));
      _messages.add(loading);
      _sending = true;
    });
    _controller.clear();
    _scrollToBottom();

    var reply = ChatMessage(text: 'ما قدرت أجهّز طلبك المعتاد الحين 😕 حاول مرة ثانية.', sender: MessageSender.bot);
    var index = -1;
    try {
      await _refreshRememberedOrders();
      final usual = usualOrder(await _placeMemory.getAll(), terms: request.terms);
      // موضع الفقاعة بعد الانتظار: خبر عن طلب ممكن ينزل تحتها، بس ما بيحرّكها.
      index = _messages.indexOf(loading);
      if (usual == null) {
        reply = ChatMessage(
          text: AuthStore.instance.isSignedIn
              ? 'للحين ما عندي طلب سابق ${request.terms.isEmpty ? 'أعيده' : 'من «${request.terms.join(' ')}»'} 🙂 '
                  'اطلب أول مرة، وبعدها يكفي تقول لي «المعتاد».'
              : 'سجّل دخولك عشان أعرف طلباتك السابقة، وبعدها يكفي تقول لي «المعتاد».',
          sender: MessageSender.bot,
        );
      } else {
        final intent = QueryIntent(
          kind: IntentKind.order,
          label: usual.place.name,
          placeName: usual.place.name,
          orderItems: [for (final i in usual.items) RequestedItem(name: i.label, quantity: i.quantity)],
        );
        final resolved = await _catalogService.resolveOrder(businessId: usual.place.id, items: intent.orderItems);
        final message = _orderMessageFor(resolved, intent, index, shopLabel: usual.place.name);
        final lead = usual.isHabit
            ? 'طلبك المعتاد من ${usual.place.name}، طلبته ${_times(usual.times)} 👌'
            : 'للحين ما عندك طلب تكرره، فهذا آخر طلب لك من ${usual.place.name}.';
        reply = message.copyWith(text: '$lead\n${message.text}');
      }
    } on CatalogException catch (e) {
      reply = ChatMessage(text: e.message, sender: MessageSender.bot);
    } catch (_) {
      // [reply] الافتراضي بيحكيها.
    } finally {
      if (mounted) {
        setState(() {
          final at = _messages.indexOf(loading);
          if (at != -1) _messages[at] = reply;
          _sending = false;
        });
        _scrollToBottom();
        unawaited(_saveTranscript());
      }
    }
    if (index != -1 && IntentService.asksToConfirm(text)) await _autoConfirm(index);
    return true;
  }

  static String _times(int n) => switch (n) { 2 => 'مرتين', <= 10 => '$n مرات', _ => '$n مرة' };

  /// «شغلي بالعليا» بتنحفظ فوراً. «احفظ موقعي كشغلي» بنتأكد إنه هناك هلأ.
  Future<void> _saveSpot(String text, SpotStatement statement) async {
    final spot = statement.spot;
    if (statement.area case final area?) {
      await _sessionMemory.saveSpot(spot, area: area);
      if (!mounted) return;
      _showExchange(
        text,
        'تمام ✅ أتذكر إن ${spot.yours} بـ$area. قل لي «أقرب مخبز من ${spot == SavedSpot.work ? 'الشغل' : 'بيتي'}» وأدوّر هناك.',
        actionLabel: 'لا، انساه',
        onAction: () async {
          await _sessionMemory.clearSpot(spot);
          if (mounted) _showBotNote('نسيته 👌');
        },
      );
      return;
    }
    _showExchange(
      text,
      'إنت الحين ب${spot == SavedSpot.work ? 'الشغل' : 'البيت'}؟ أحفظ المكان اللي إنت فيه.',
      actionLabel: 'إيه، احفظه',
      onAction: () async {
        if (await _saveCurrentLocationAs(spot) && mounted) _showBotNote('تمام ✅ حفظت موقع ${spot.yours}.');
      },
    );
  }

  Future<bool> _saveCurrentLocationAs(SavedSpot spot) async {
    try {
      final position = await _getPosition();
      await _sessionMemory.saveSpot(spot, lat: position.latitude, lng: position.longitude);
      return true;
    } on LocationException catch (e) {
      if (mounted) _showBotNote(e.message);
    } catch (_) {
      if (mounted) _showBotNote('ما قدرت أحدد موقعك الحين 😕 حاول مرة ثانية.');
    }
    return false;
  }

  /// بيته أو شغله محفوظ كمنطقة: البحث يصير فيها. ومحفوظ كنقطة: نقطة
  /// الانطلاق بتكفي، وكلمة «الشغل» ما بتنفع اسم منطقة.
  Future<List<QueryIntent>> _aroundSavedSpot(String text, List<QueryIntent> intents) async {
    final spot = searchesNearWork(text)
        ? SavedSpot.work
        : _homeMention.hasMatch(text)
            ? SavedSpot.home
            : null;
    if (spot == null) return intents;
    final saved = await _sessionMemory.getSpot(spot);
    return [
      for (final intent in intents)
        intent.kind == IntentKind.place && (intent.area == null || isSpotWord(intent.area!))
            ? intent.withArea(saved?.area)
            : intent,
    ];
  }

  Future<void> _recallProfessional(String text, ProfessionalRecall recall) async {
    final all = (await _personalMemory.load()).professionalsOf(AuthStore.instance.customer?.id);
    if (!mounted) return;
    final label = recall.profession.label;
    final known = all.where((p) => p.profession == recall.profession.slug).toList();
    if (known.isEmpty) {
      _showExchange(
        text,
        AuthStore.instance.isSignedIn
            ? 'ما أتذكر $label طلبته من هنا 🤔 أتذكر اللي ترسل لهم طلب من التطبيق.'
            : 'سجّل دخولك عشان أعرف مين طلبت قبل.',
        actionLabel: 'دوّر لي على أقرب $label',
        onAction: () => _sendQuickReply('أقرب $label'),
      );
      return;
    }
    if (recall.again) {
      await _requestAgain(text, known.first);
      return;
    }
    _showExchange(
      text,
      [
        'أتذكر 👌 ${professionalPhrase(known.first)}.',
        if (known.length > 1) ...['وقبله:', for (final p in known.skip(1).take(3)) '• ${professionalPhrase(p)}'],
      ].join('\n'),
      actionLabel: 'اطلب ${known.first.name} مرة ثانية',
      onAction: () {
        if (!_sending) _requestAgain('أبي أطلب ${known.first.name} مرة ثانية', known.first);
      },
    );
  }

  /// بطاقته بتنجاب من جديد: ممكن غيّر منطقته أو وقّف شغل، وبطاقة قديمة
  /// بتبعت طلب ما بيوصل.
  Future<void> _requestAgain(String text, RememberedProfessional known) async {
    final loading = ChatMessage(text: 'أشوف إذا ${known.name} متاح…', sender: MessageSender.bot, isLoading: true);
    setState(() {
      _messages.add(ChatMessage(text: text, sender: MessageSender.user));
      _messages.add(loading);
      _sending = true;
    });
    _controller.clear();
    _scrollToBottom();

    var reply = ChatMessage(text: 'ما قدرت أوصل لـ${known.name} الحين 😕 حاول مرة ثانية.', sender: MessageSender.bot);
    try {
      final origin = await _resolveOrigin('');
      final found =
          await _professionalsService.search(lat: origin.lat, lng: origin.lng, profession: known.profession);
      final same = found.where((p) => p.id == known.id).firstOrNull;
      final index = _messages.indexOf(loading);
      reply = found.isEmpty
          ? ChatMessage(
              text: '${known.name} مو متاح قريب منك الحين، وما لقيت ${known.professionLabel} غيره 😕',
              sender: MessageSender.bot,
            )
          : _professionalsMessage(
              text: same != null
                  ? 'هذا ${known.name} 👇 اكتب له وش الشغلة وأكّد.'
                  : '${known.name} مو متاح قريب منك الحين 😕 بس هذولا قريبين:',
              intent: IntentService.byProfessionSlug(known.profession),
              professionals: found,
              selected: same,
              origin: origin,
              index: index,
            );
    } on LocationException catch (e) {
      reply = ChatMessage(text: e.message, sender: MessageSender.bot);
    } on ProfessionalsException catch (e) {
      reply = ChatMessage(text: e.message, sender: MessageSender.bot);
    } catch (_) {
      // [reply] الافتراضي بيحكيها.
    } finally {
      if (mounted) {
        setState(() {
          final at = _messages.indexOf(loading);
          if (at != -1) _messages[at] = reply;
          _sending = false;
        });
        _scrollToBottom();
        unawaited(_saveTranscript());
      }
    }
  }

  /// «تذكر إن الشاورما هون مالحة». المحل: اللي سمّاه، وإلا اللي قدامه.
  Future<bool> _saveNote(String text, NoteStatement note) async {
    final known = <String, RememberedPlace>{
      for (final p in await _placeMemory.getAll()) p.id: p,
      for (final m in _messages) ...{
        for (final p in m.places ?? const <PlaceResult>[]) p.osmId: RememberedPlace(id: p.osmId, name: p.name),
        if (m.requestFlow?.catalog case final c?) c.businessId: RememberedPlace(id: c.businessId, name: c.businessName),
      },
    };
    if (!mounted) return true;
    final named = placesNamed(known.values.toList(), note.terms);
    final place = named.length == 1 ? (id: named.single.id, name: named.single.name) : _placeInFront();
    // سمّى أكثر من محل، أو ما قال «هون»: ما بنربطها بمحل بالتخمين.
    if (place == null || (named.length != 1 && !note.here)) {
      if (!note.explicit && !note.here) return false;
      _showExchange(text, 'عن أي محل؟ 🤔 قل لي «ملاحظة على» واسم المحل، وبعدها نقطتين والملاحظة.');
      return true;
    }
    final saved = await _personalMemory.addNote(placeId: place.id, placeName: place.name, text: note.text);
    if (!mounted) return true;
    _showExchange(
      text,
      'تمام ✅ أتذكر عن ${place.name}: «${saved.text}». أوريك إياها لما يطلع معك أو تطلب منه.',
      actionLabel: 'امسحها',
      onAction: () async {
        await _personalMemory.removeNote(saved);
        if (mounted) _showBotNote('مسحتها 👌');
      },
    );
    return true;
  }

  /// المحل اللي عم يحكي عنه: آخر سلّة، أو نتيجة وحدة. قائمة محلات ما بتحدد.
  ({String id, String name})? _placeInFront() {
    for (final m in _messages.reversed) {
      if (m.requestFlow?.catalog case final c?) return (id: c.businessId, name: c.businessName);
      final places = m.places ?? const <PlaceResult>[];
      if (places.length == 1) return (id: places.single.osmId, name: places.single.name);
      if (places.isNotEmpty) return null;
    }
    return null;
  }

  ChatMessage _recallMessage(RecallQuestion question, MemoryAnswer answer) {
    final cards = [
      for (final hit in answer.hits)
        if (hit.place case final place?) place,
    ];
    final category = question.category;
    final first = answer.hits.firstOrNull;
    final items = answer.event?.items ?? const <RememberedItem>[];

    // خطوة وحدة بعد الجواب: يعيد طلبه، أو يطلب من نفس المحل، أو يدوّر على
    // غيره إذا ما عندنا جواب.
    final (String, String)? next = first != null && first.isOrderable && items.isNotEmpty
        ? ('اطلب نفسه مرة ثانية', 'اطلب لي من ${first.name} ${answer.event!.itemsText}')
        : first != null && first.isOrderable
            ? ('اطلب من ${first.name}', 'أبي أطلب من ${first.name}')
            : first == null && category != null
                ? ('دوّر لي على أقرب ${category.label}', 'أقرب ${category.label}')
                : null;

    return ChatMessage(
      text: answer.text,
      sender: MessageSender.bot,
      places: cards.isEmpty ? null : cards,
      onOrder: cards.any((p) => p.isOurs) ? _openCatalog : null,
      actionLabel: next?.$1,
      onAction: next == null ? null : () => _sendQuickReply(next.$2),
    );
  }

  /// أنواع يستاهل نسأل عن اسمها لما يحكي «رحت على مخبز» بس. ما نسأل اللي
  /// رجع من مستشفى أي مستشفى كان.
  static const Set<String> _askNameFor = {'bakery', 'restaurant', 'cafe', 'sweets', 'supermarket', 'butcher'};

  Future<bool> _rememberVisit(String text, VisitStatement visit) async {
    final all = await _placeMemory.getAll();
    if (!mounted) return true;

    ({String id, String name})? known;
    final name = visit.name;
    if (name != null) {
      final shown = findShownShop(_findLastShown()?.places ?? const [], name: name);
      final remembered = shown == null
          ? findShownShop([for (final p in all) if (p.place != null) p.place!], name: name)
          : null;
      final match = shown ?? remembered;
      if (match != null) known = (id: match.osmId, name: match.name);
    } else {
      // «رحت على المخبز» وهو فاتح طريق مخبز واحد قبلها: هو المقصود.
      final recent = all.where((p) =>
          p.categorySlug == visit.category.slug &&
          p.events.any((e) => e.kind == MemoryKind.directions && DateTime.now().difference(e.at) < const Duration(days: 2)));
      if (recent.length == 1) known = (id: recent.single.id, name: recent.single.name);
    }

    if (known == null && name == null) {
      if (!_askNameFor.contains(visit.category.slug)) return false;
      _showExchange(text, 'صحتين 😋 وش اسمه؟ قل لي «رحت على ${visit.category.word} …» مع الاسم وأتذكره.');
      return true;
    }

    // «امبارح» بلا ساعة: الظهر، نص اليوم اللي حكى عنه.
    final from = visit.range?.from;
    final now = DateTime.now();
    final at = from == null || !from.isBefore(DateTime(now.year, now.month, now.day))
        ? now
        : DateTime(from.year, from.month, from.day, 12);
    final placeName = known?.name ?? name!;
    final id = await _placeMemory.rememberVisit(
      placeName,
      knownId: known?.id,
      categorySlug: visit.category.slug,
      at: at,
    );
    if (!mounted) return true;
    _showExchange(
      text,
      'تمام ✅ أتذكر إنك رحت على $placeName ${memoryWhen(at)}.',
      actionLabel: 'لا، انساه',
      onAction: () async {
        await _placeMemory.forgetLastVisit(id);
        if (mounted && _visitCheck?.place.id == id) setState(() => _visitCheck = null);
        if (mounted) _showBotNote('نسيته 👌');
      },
    );
    // حكى للتو إنه راح: أحسن وقت نسأله، وما في داعي ننتظر.
    final saved = await _placeMemory.find(id);
    final event = saved?.events.where((e) => e.kind == MemoryKind.visited).firstOrNull;
    if (mounted && saved != null && event != null && saved.opinion == null && reviewableCategories.contains(saved.categorySlug)) {
      setState(() => _visitCheck = (place: saved, event: event));
    }
    return true;
  }

  /// رسالة العميل ورد جاهز عليها، ومعه زر إذا في خطوة بعده.
  void _showExchange(
    String text,
    String reply, {
    String? actionLabel,
    VoidCallback? onAction,
    bool onDeviceOnly = false,
  }) {
    setState(() {
      _messages.add(ChatMessage(text: text, sender: MessageSender.user, onDeviceOnly: onDeviceOnly));
      _messages.add(ChatMessage(
        text: reply,
        sender: MessageSender.bot,
        actionLabel: actionLabel,
        onAction: onAction,
        onDeviceOnly: onDeviceOnly,
      ));
    });
    _controller.clear();
    _scrollToBottom();
    unawaited(_saveTranscript());
  }

  /// «أكّد الطلب» مكتوبةً أو منطوقة: يؤكّد آخر طلب مفتوح بالمحادثة كأن
  /// المستخدم ضغط زر التأكيد في بطاقته، ثم يرد بالنتيجة الفعلية — البطاقة
  /// قد تكون فوق الشاشة، فالرد هو اللي يقول له إن طلبه وصل أو ليش ما وصل.
  Future<void> _confirmFromChat(String text) async {
    // آخر بطاقة طلب فقط: سلّة قديمة تُركت فوقها ما تُرسل بأمر قيل بعد سلّة
    // أحدث. وقائمة محلات أو مقارنة لسه ما اختار منها تُحسب بطاقة طلب هنا —
    // بدونها كانت «أكّد» بعدها تتخطّاها وتؤكّد سلّة أقدم من فوق.
    final flowIndex = _messages.lastIndexWhere((m) =>
        m.requestFlow != null ||
        m.professionalFlow != null ||
        (m.shopOptions?.isNotEmpty ?? false) ||
        (m.priceComparisons?.isNotEmpty ?? false));

    setState(() {
      _messages.add(ChatMessage(text: text, sender: MessageSender.user));
      _messages.add(ChatMessage(text: 'أأكّد طلبك الحين…', sender: MessageSender.bot, isLoading: true));
      _sending = true;
    });
    _controller.clear();
    _scrollToBottom();
    final replyIndex = _messages.length - 1;

    var reply = 'ما قدرت أأكّد طلبك الحين، حاول مرة ثانية.';
    try {
      reply = await _confirmFlowAt(flowIndex);
    } finally {
      if (mounted) {
        setState(() {
          _messages[replyIndex] = ChatMessage(text: reply, sender: MessageSender.bot);
          _sending = false;
        });
        _scrollToBottom();
        unawaited(_saveTranscript());
      }
    }
  }

  /// رسائل «اختر من وين تطلب» لطلبٍ قال صاحبه "وأكّده" — يتأكّد لما يختار.
  final Set<int> _confirmWhenPicked = {};

  /// "…وأكّد الطلب": يؤكّد السلّة اللي جهزت للتو بنفس مسار الزر، ويضيف رداً
  /// بالنتيجة. سلّة ناقصة صنفاً ما تتأكّد لحالها — العميل قال "أكّد" على طلب
  /// كامل، والناقص لازم يشوفه قبل ما يوصل المحل.
  Future<void> _autoConfirm(int index) async {
    if (!mounted || index >= _messages.length) return;
    final flow = _messages[index].requestFlow;
    if (flow == null || flow.cart.isEmpty || flow.stage != RequestFlowStage.confirming) return;

    // «…وأكّد» انقالت قبل ما يشوف السلّة: صنف فيه حساسيته ما بينبعت لحاله.
    final conflicts = dietConflicts(
      (await _personalMemory.load()).diet.where((d) => d.kind != DietKind.avoid).toList(),
      [for (final line in flow.cart.lines) line.label],
    );
    if (!mounted) return;

    final String reply;
    if (conflicts.isNotEmpty) {
      reply = 'ما أكّدت الطلب للحين. ${conflicts.first.text} راجع السلّة فوق 👆 وإذا تبيه قل لي «أكّد» وأرسله.';
    } else if (flow.missingItems.isNotEmpty) {
      reply = 'ما أكّدت الطلب لأن ${flow.missingItems.join(' و')} مو موجود عند ${flow.catalog.businessName} — '
          'راجع السلّة فوق 👆 وإذا تناسبك قل لي «أكّد» وأرسلها.';
    } else {
      reply = await _confirmFlowAt(index);
    }
    if (!mounted) return;
    setState(() => _messages.add(ChatMessage(text: reply, sender: MessageSender.bot, onDeviceOnly: conflicts.isNotEmpty)));
    _scrollToBottom();
  }

  /// هل آخر رد لـMIVO سلّة (أو طلب صاحب مهنة) تنتظر التأكيد؟ — الشرط اللي
  /// يخلّي "تمام" وحدها تأكيداً.
  bool _lastReplyAwaitsConfirm() {
    final last = _messages.lastWhere((m) => m.sender == MessageSender.bot && !m.isLoading,
        orElse: () => ChatMessage(text: '', sender: MessageSender.user));
    final flow = last.requestFlow;
    if (flow != null) {
      return flow.stage == RequestFlowStage.confirming && flow.cart.isNotEmpty;
    }
    return last.professionalFlow?.stage == ProfessionalFlowStage.confirming;
  }

  /// يؤكّد تدفّق الطلب في [index] بنفس مسار زر البطاقة، ويرجّع رد MIVO.
  Future<String> _confirmFlowAt(int index) async {
    const noOpenOrder = 'ما عندك طلب مفتوح أأكّده 🤔 قل لي وش تبي تطلب ومن وين، وأجهّزه لك.';
    if (index == -1) return noOpenOrder;

    final message = _messages[index];
    if (message.requestFlow == null && message.professionalFlow == null) {
      return (message.shopOptions?.isNotEmpty ?? false)
          ? 'اختر المحل اللي تبي تطلب منه من القائمة فوق 👆 وبعدها قل لي «أكّد» وأرسله.'
          : 'اضغط «اطلبه» عند المحل اللي يناسبك فوق 👆 وأجهّز لك السلّة، وبعدها قل لي «أكّد».';
    }

    final requestFlow = _messages[index].requestFlow;
    if (requestFlow != null) {
      final shop = requestFlow.catalog.businessName;
      switch (requestFlow.stage) {
        case RequestFlowStage.submitted:
          return 'طلبك من $shop وصلهم من قبل ✅ تبي تطلب شي ثاني؟';
        case RequestFlowStage.submitting:
          return 'طلبك من $shop ينرسل الحين ⏳';
        case RequestFlowStage.browsing:
        case RequestFlowStage.confirming:
          if (requestFlow.cart.isEmpty) {
            return 'سلّتك من $shop فاضية للحين 🛒 أضف اللي تبغاه أو قل لي وش تبي، وأأكّده لك.';
          }
      }
      await _confirmRequest(index);
      final after = _messages[index].requestFlow!;
      if (after.stage == RequestFlowStage.submitted) {
        return after.noteMissed
            ? 'تم ✅ أكّدت طلبك من $shop، بس ملاحظتك ما وصلتهم. قل لهم عنها لما يتواصلوا معك.'
            : 'تم ✅ أكّدت طلبك من $shop، ويتواصلون معك قريباً على رقمك.';
      }
      return after.errorMessage ??
          'ما أكّدت الطلب للحين — سجّل دخولك عشان يوصل لـ$shop باسمك ورقمك، وبعدها قل لي «أكّد».';
    }

    final professionalFlow = _messages[index].professionalFlow!;
    final selected = professionalFlow.selected;
    switch (professionalFlow.stage) {
      case ProfessionalFlowStage.submitted:
        return 'طلبك وصل لـ${selected?.name ?? 'صاحب المهنة'} من قبل ✅ تبي شي ثاني؟';
      case ProfessionalFlowStage.submitting:
        return 'طلبك لـ${selected?.name ?? 'صاحب المهنة'} ينرسل الحين ⏳';
      case ProfessionalFlowStage.browsing:
        return 'اختر من القائمة فوق مين تبيه، وبعدها قل لي «أكّد» وأرسل له طلبك 👆';
      case ProfessionalFlowStage.confirming:
        break;
    }
    final confirm = _messages[index].onConfirmProfessionalRequest;
    if (confirm == null || selected == null) return noOpenOrder;
    await confirm(null);
    final after = _messages[index].professionalFlow!;
    if (after.stage == ProfessionalFlowStage.submitted) {
      return 'تم ✅ وصل طلبك لـ${selected.name}، وبيتصل فيك قريباً.';
    }
    return after.errorMessage ??
        'ما أرسلت الطلب للحين — سجّل دخولك عشان يوصل لـ${selected.name} اسمك ورقمك، وبعدها قل لي «أكّد».';
  }

  Future<void> _answerWeatherQuestion(String text) async {
    setState(() {
      _messages.add(ChatMessage(text: text, sender: MessageSender.user));
      _sending = true;
    });
    _controller.clear();
    _scrollToBottom();

    await _refreshWeather();
    final weather = _weather;

    setState(() {
      _messages.add(ChatMessage(
        // بلا موقع أو بلا قراءة ما نخترع جواباً — نقولها صراحة ونعرض ما نقدر
        // عليه فعلاً، تماماً مثل بقية حالات تعذّر الموقع.
        text: weather == null
            ? 'ما قدرت أعرف حالة الجو عندك الحين 😕 بس أقدر أدلّك على أقرب مكان أو عرض.'
            : [
                weather.descriptionAr,
                if (weather.suggestion != null) weather.suggestion!.line,
              ].join(' — '),
        sender: MessageSender.bot,
      ));
      _sending = false;
    });
    _scrollToBottom();
    unawaited(_saveTranscript());
  }

  /// يحوّل تسجيل المستخدم إلى نص ويرسله فوراً — بلا ضغطة إرسال ثانية.
  ///
  /// مستخدم الصوت اختار ألا يكتب أصلاً، فإيقافه عند حقل ممتلئ ينتظر ضغطة
  /// يلغي فائدة المايك. النص يظهر في فقاعة المستخدم على كل حال، فإن أخطأ
  /// التحويل يبان الخطأ ويُعاد الطلب بدل ما ينتظر مراجعة قبل كل إرسال.
  Future<void> _handleRecorded(String filePath, VoiceSignals signals) async {
    if (_transcribing || _sending) return;
    setState(() => _transcribing = true);

    // نفس منطق [BackendWarmup] مع الكتابة: مستخدم الصوت ما يكتب أبداً، فبدون
    // هالنداء يوصل أول تسجيل لخادم نايم فيدفع زمن الإيقاظ فوق زمن التحويل.
    BackendWarmup.ping();

    var transcribed = false;
    try {
      final result = await _transcribeService.transcribe(filePath);
      if (!mounted) return;

      switch (result.status) {
        case TranscriptionStatus.ok:
          _controller.text = result.text;
          _controller.selection = TextSelection.collapsed(offset: result.text.length);
          // سرعة الكلام ما تنحسب إلا الحين: عدد الكلمات ما نعرفه قبل التحويل.
          _pendingVoice = signals.withTranscript(result.text);
          transcribed = true;
        case TranscriptionStatus.noSpeech:
          _showBotNote('ما سمعتك زين 🎙 قرّب الجوال شوي وجرّب مرة ثانية.');
        case TranscriptionStatus.failed:
          _showBotNote('ما قدرت أحوّل صوتك لنص الحين 😕 جرّب مرة ثانية أو اكتب طلبك.');
      }
    } finally {
      // المقطع مرفوع وانتهى دوره — ما نخلي تسجيلات المستخدم قاعدة بالجهاز.
      unawaited(VoiceRecordingService.deleteFile(filePath));
      if (mounted) setState(() => _transcribing = false);
    }

    // الإرسال بعد إطفاء [_transcribing] لا داخله: [_handleSend] يمسك حالة
    // الانشغال بنفسه، ولو تداخلت الحالتان لبقي المؤلّف معطّلاً بعد الرد.
    if (transcribed) await _handleSend();
  }

  /// رُفض إذن المايك أو تعذّر تشغيله — نفس أسلوب رسائل الموقع: سبب مفهوم
  /// وزر يوصل لمكان الحل بدل ما نترك المستخدم يدوّر بالإعدادات.
  void _handleMicUnavailable() {
    _showBotNote(
      'محتاج إذن المايكروفون عشان أسمع طلبك 🎙',
      actionLabel: 'فتح الإعدادات',
      onAction: () => Geolocator.openAppSettings(),
    );
  }

  /// ملاحظة قصيرة من MIVO داخل المحادثة (لا نتائج معها) — أنسب من SnackBar
  /// لأن كل كلام MIVO الثاني يوصل كفقاعة.
  void _showBotNote(String text, {String? actionLabel, VoidCallback? onAction}) {
    setState(() {
      _messages.add(ChatMessage(
        text: text,
        sender: MessageSender.bot,
        actionLabel: actionLabel,
        onAction: onAction,
      ));
    });
    _scrollToBottom();
  }

  /// يُشغَّل من حبات الاقتراح السريع أسفل نتائج البحث (مثل "أبغى أرخص") —
  /// يمرّ عبر نفس خط أنابيب التصنيف الفعلي بدل فلترة وهمية على القائمة
  /// المعروضة، تماماً كما تفعل chips الاقتراحات الأولية أعلى الشاشة.
  void _sendQuickReply(String text) {
    if (_sending) return;
    // حبة اقتراح أثناء تعديل مفتوح = تخلٍّ عن التعديل، لا تعديل بنصها.
    if (_editingMessage != null) setState(() => _editingMessage = null);
    _controller.text = text;
    _handleSend();
  }

  /// يفتح تصفّح منتجات وعروض نشاط حقيقي (source == 'rico') تم اختياره من
  /// نتائج بحث فعلية — يجلبها من rico-backend ويعرضها كبطاقة قابلة للاختيار
  /// ضمن [RequestFlow]، بديلاً حقيقياً لتدفّق الطلب التجريبي القديم.
  Future<void> _openCatalog(PlaceResult place) async {
    final index = _messages.length;
    setState(() {
      _messages.add(ChatMessage(text: 'أجهّز لك قائمة ${place.name}…', sender: MessageSender.bot, isLoading: true));
    });
    _scrollToBottom();

    try {
      final catalog = await _catalogService.fetchCatalog(place.osmId);
      if (catalog.isEmpty) {
        setState(() {
          _messages[index] = ChatMessage(
            text: 'ما لقيت منتجات أو عروض متوفرة لـ ${place.name} الحين 😕',
            sender: MessageSender.bot,
          );
        });
        return;
      }

      setState(() {
        _messages[index] = ChatMessage(
          text: 'هذي منتجات وعروض ${place.name}، أضف اللي تبغاه للسلّة:',
          sender: MessageSender.bot,
          requestFlow: RequestFlow(catalog: catalog),
          catalogActions: _catalogActionsFor(index),
        );
      });
    } on CatalogException catch (e) {
      setState(() => _messages[index] = ChatMessage(text: e.message, sender: MessageSender.bot));
    } catch (_) {
      setState(() =>
          _messages[index] = ChatMessage(text: 'ما قدرت أجيب المنتجات والعروض الحين 😕', sender: MessageSender.bot));
    } finally {
      _scrollToBottom();
    }
  }

  /// أفعال بطاقة المتجر لرسالة بعينها — تُبنى مرة واحدة هنا لأن للسلّة الآن
  /// مدخلين: تصفّح المستخدم للقائمة بنفسه، وطلب منطوق جهّزناه له.
  /// يضيف صنفاً اقترحناه («تقصد أرز بحليب؟») للسلّة عند ضغط حبّته.
  ///
  /// يحل المعرّف من الكتالوج الواصل مع الرد نفسه بدل ما يطلبه من جديد، ويشيل
  /// الحبّة بعد الإضافة — السؤال انجاوب، فعرضه مرة ثانية يخلي المستخدم يشك
  /// إذا ضغطته أصلاً.
  void _addSuggestion(int index, OrderSuggestion suggestion) {
    if (index >= _messages.length) return;
    final message = _messages[index];
    final catalog = message.requestFlow?.catalog;
    if (catalog == null) return;

    final remaining = (message.orderSuggestions ?? const <OrderSuggestion>[])
        .where((s) => s.itemId != suggestion.itemId)
        .toList();

    if (suggestion.itemType == 'deal') {
      final deals = catalog.deals.where((d) => d.id == suggestion.itemId);
      if (deals.isEmpty) return;
      _updateFlow(index, (f) => f.copyWith(cart: f.cart.add(CartLine.fromDeal(deals.first)), clearError: true));
    } else {
      final products = catalog.products.where((p) => p.id == suggestion.itemId);
      if (products.isEmpty) return;
      _updateFlow(index, (f) => f.copyWith(cart: f.cart.add(CartLine.fromProduct(products.first)), clearError: true));
    }

    if (!mounted) return;
    setState(() => _messages[index] = _messages[index].copyWith(orderSuggestions: remaining));
  }

  CatalogFlowActions _catalogActionsFor(int index) {
    return CatalogFlowActions(
      onAddProduct: (product) => _updateFlow(index, (f) => f.copyWith(
            cart: f.cart.add(CartLine.fromProduct(product)),
            clearError: true,
          )),
      onAddDeal: (deal) => _updateFlow(index, (f) => f.copyWith(
            cart: f.cart.add(CartLine.fromDeal(deal)),
            clearError: true,
          )),
      onSetQuantity: (type, id, quantity) => _setCartQuantity(index, type, id, quantity),
      onReview: () => _updateFlow(index, (f) => f.copyWith(stage: RequestFlowStage.confirming, clearError: true)),
      onSelectCategory: (category) => _updateFlow(
        index,
        (f) => category == null
            ? f.copyWith(clearCategory: true, showAllProducts: false)
            : f.copyWith(activeCategory: category, showAllProducts: false),
      ),
      onToggleShowAll: () => _updateFlow(index, (f) => f.copyWith(showAllProducts: !f.showAllProducts)),
      onConfirm: () => _confirmRequest(index),
      onRequestLogin: () => _signInThenConfirm(index),
      onNoteChanged: (note) => _updateFlow(index, (f) => f.copyWith(note: note, clearNote: note == null)),
      onBack: () => _updateFlow(index, (f) => f.copyWith(stage: RequestFlowStage.browsing, clearError: true)),
    );
  }

  /// "بدي أطلب من مطعم الماهر كنافة نابلسية وأرز بحليب" — يحلّ المحل، يطابق
  /// الأصناف مع قائمته الحقيقية، ويفتح السلّة جاهزة على خطوة المراجعة.
  ///
  /// الأصناف غير الموجودة تُقال صراحةً في نص الرسالة. السكوت عنها أسوأ عطل
  /// ممكن هنا: المستخدم يضغط "أكّد" وهو يظن أن الأربعة كلها بالسلّة، وما يكتشف
  /// نقص اثنين إلا حين يتصل المحل.
  Future<ChatMessage> _resolveOrderMessage(
    QueryIntent intent,
    ({double lat, double lng, bool offerSaveHome}) origin,
    int index,
  ) async {
    final placeName = intent.placeName;
    final categorySlug = intent.slug;

    // "شو المطاعم القريبة؟" ثم "بدي أطلب من الثاني": المحل واحد من اللي
    // عرضناها للتو، فنطلب منه بمعرّفه. البحث بالاسم بدل هذا قد يرجّع محلاً
    // آخر بنفس الاسم بعيداً عنه — غير اللي شافه بالقائمة وقرر يطلب منه.
    final shown = _findLastShown()?.places;
    final shownShop = shown == null
        ? null
        : findShownShop(shown, position: intent.referencedPosition, name: placeName);
    if (shownShop != null) return _orderFromShownShop(shownShop, intent, index);

    // أشار لرقم بلا اسم، والرقم ما عاد يطابق شي بالقائمة — نسأل بدل ما
    // نطلب من محل ما اختاره.
    if (placeName == null && intent.referencedPosition != null) {
      return ChatMessage(
        text: 'ما عرفت أي محل تقصد من القائمة 🤔 قل لي اسمه أو رقمه.',
        sender: MessageSender.bot,
      );
    }

    // بلا اسم محل ولا فئة ما نعرف من وين نطلب أصلاً.
    if (placeName == null && categorySlug == null) {
      return ChatMessage(text: 'ما فهمت من وين تبي تطلب، قل لي اسم المحل 👌', sender: MessageSender.bot);
    }

    ResolvedOrder resolved;
    try {
      resolved = await _catalogService.resolveOrder(
        placeName: placeName,
        // الموقع يُبعث للطلب اللي بلا اسم محل بس — هناك الخادم يحتاجه
        // ليرتّب المحلات القريبة بمن عنده طلبه.
        categorySlug: placeName == null ? categorySlug : null,
        lat: placeName == null ? origin.lat : null,
        lng: placeName == null ? origin.lng : null,
        items: intent.orderItems,
      );
    } on CatalogException catch (e) {
      return ChatMessage(text: e.message, sender: MessageSender.bot);
    } catch (_) {
      return ChatMessage(text: 'ما قدرت أجهّز طلبك الحين 😕', sender: MessageSender.bot);
    }

    // ما سمّى محلاً: نعرض عليه المحلات القريبة مرتّبة بمن عنده طلبه، ويقرر
    // هو. الاختيار نيابةً عنه يخفي عنه إن فيه أقرب أو عنده طلبه كاملاً.
    if (resolved.needsShopChoice) {
      return _shopChoiceMessage(resolved, intent, index);
    }

    return _orderMessageFor(resolved, intent, index, shopLabel: placeName);
  }

  /// "اتصل على مطعم الماهر" — يلقى المحل ويفتح تطبيق الهاتف برقمه.
  ///
  /// MIVO ما يتصل بنفسه: يجهّز الرقم، والمستخدم يضغط اتصال (iOS يطلب
  /// موافقته أصلاً). المحل يُحل مثل الطلب بالضبط — من آخر قائمة عرضناها
  /// أولاً ([findShownShop])، وإلا بالبحث باسمه حول موقعه.
  Future<ChatMessage> _resolveCallMessage(
    QueryIntent intent,
    ({double lat, double lng, bool offerSaveHome}) origin,
  ) async {
    final name = intent.placeName;
    final shown = _findLastShown()?.places;
    final shownShop = shown == null ? null : findShownShop(shown, position: intent.referencedPosition, name: name);
    if (shownShop != null) return _callMessageFor(shownShop, dial: true);

    if (name == null) {
      return ChatMessage(text: 'ما عرفت أي محل تبي تتصل عليه 🤔 قل لي اسمه.', sender: MessageSender.bot);
    }

    List<PlaceResult> found;
    try {
      found = await _placesService.search(
        userLat: origin.lat,
        userLng: origin.lng,
        // الخادم يقبل ٦٠ حرفاً لاسم المحل، وأطول من كذا ما هو اسم محل.
        brandHint: name.length > 60 ? name.substring(0, 60) : name,
        // اللي يتصل على محل بالاسم يعرفه، فما يلزم يكون جنبه — بس الأقرب أولاً.
        radiusMeters: 30000,
      );
    } on PlacesException catch (e) {
      return ChatMessage(text: e.message, sender: MessageSender.bot);
    }

    if (found.isEmpty) {
      return ChatMessage(
        text: 'ما لقيت محل باسم "$name" قريب منك 😕 تأكد من الاسم، أو قل لي وش تبي وأدوّر لك على أقرب محل.',
        sender: MessageSender.bot,
      );
    }

    // الأقرب اللي عنده رقم — "صيدلية النهدي" لها فروع كثيرة، وأقربها هو اللي
    // يقصده غالباً. ونفتح الهاتف على طول بس إذا الاسم يطابق فعلاً: نتيجة
    // بحث تقريبية تستاهل نظرة قبل ما يرن على محل غلط.
    final withPhone = found.where((p) => p.phone?.trim().isNotEmpty ?? false).toList();
    final place = withPhone.isNotEmpty ? withPhone.first : found.first;
    return _callMessageFor(place, dial: findShownShop([place], name: name) != null);
  }

  ChatMessage _callMessageFor(PlaceResult place, {required bool dial}) {
    final phone = place.phone?.trim();
    // محل مسجّل عندنا: الطلب منه من هنا أسهل من مكالمة، فنقولها.
    final orderable = place.isOurs;

    if (phone == null || phone.isEmpty) {
      return ChatMessage(
        text: orderable
            ? 'لقيت ${place.name} بس رقمه مو عندي 😕 تقدر تطلب منهم من هنا مباشرة 🛒'
            : 'لقيت ${place.name} بس رقمه مو عندي 😕 هذا موقعه، ولو تبي تطلب شي من محل قريب قل لي وأجهّزه لك 🛒',
        sender: MessageSender.bot,
        places: [place],
        onOrder: orderable ? _openCatalog : null,
      );
    }

    if (dial) {
      unawaited(VisitReminders.askOnce(context, place).then((_) => openDialer(phone)).then((opened) async {
        if (opened) await _placeMemory.remember(place, MemoryKind.called);
      }));
    }

    return ChatMessage(
      text: orderable
          ? 'هذا رقم ${place.name}: $phone 📞\nوإذا تبي، أطلب لك منهم من هنا بدون مكالمة 🛒'
          : 'هذا رقم ${place.name}: $phone 📞\nولو تبي تطلب شي من محل قريب، قل لي وأجهّزه لك 🛒',
      sender: MessageSender.bot,
      places: [place],
      onOrder: orderable ? _openCatalog : null,
    );
  }

  /// طلب من محل ظاهر بآخر نتائج — نفس مسار المحل المضغوط من قائمة الاختيار
  /// ([_pickOrderShop]): بالمعرّف، وبنفس رسالة السلّة.
  Future<ChatMessage> _orderFromShownShop(PlaceResult place, QueryIntent intent, int index) async {
    // نتائج Google/OSM الاحتياطية ما لها قائمة عندنا ولا أحد يستقبل الطلب —
    // نقولها صراحة بدل ما نتظاهر بطلب ما راح يوصل.
    if (!place.isOurs) {
      return ChatMessage(
        text: '${place.name} مو مسجّل عندنا للحين، فما أقدر أطلب منه 😕 '
            'اختر محل ثاني من القائمة، أو قل لي وش تبي وأدوّر لك على محل عنده.',
        sender: MessageSender.bot,
      );
    }

    try {
      final resolved = await _catalogService.resolveOrder(businessId: place.osmId, items: intent.orderItems);
      return _orderMessageFor(resolved, intent, index, shopLabel: place.name);
    } on CatalogException catch (e) {
      return ChatMessage(text: e.message, sender: MessageSender.bot);
    } catch (_) {
      return ChatMessage(text: 'ما قدرت أجهّز طلبك من ${place.name} الحين 😕', sender: MessageSender.bot);
    }
  }

  /// يبني رسالة الطلب من نتيجة مطابقة — يشترك فيها مساران: محل سمّاه العميل،
  /// ومحل ضغطه من المحلات المعروضة عليه. النتيجة واحدة بالحالتين، فالفرق
  /// الوحيد هو الاسم اللي نذكره حين ما يرجّع الخادم محلاً أصلاً.
  ChatMessage _orderMessageFor(
    ResolvedOrder resolved,
    QueryIntent intent,
    int index, {
    String? shopLabel,
  }) {
    final catalog = resolved.catalog;
    if (catalog == null) {
      return ChatMessage(
        text: shopLabel != null
            ? 'ما لقيت محل باسم "$shopLabel" 😕 جرّب تكتب اسمه كامل، أو قل لي وش تبي وأنا أدوّر لك على أقرب محل.'
            // ما سمّى محلاً، فما ينفع نقول "ما لقيت محل باسم كذا" — المشكلة
            // إن ما فيه ${intent.label} مسجّل قريب منه، وهذا كلام ثاني.
            : 'ما لقيت ${intent.label} قريب منك عنده طلبك 😕 جرّب توسّع نطاقك أو سمّي لي المحل.',
        sender: MessageSender.bot,
      );
    }

    final shop = resolved.businessName ?? shopLabel ?? intent.label;

    // محل مسجّل بلا قائمة بعد — "هذي قائمتهم" وما فيها ولا صنف رد أسوأ من
    // الصمت. نقولها صراحة بدل ما نعرض بطاقة فاضية يتصفّحها بلا فايدة.
    if (catalog.products.isEmpty && catalog.deals.isEmpty) {
      return ChatMessage(
        text: 'لقيت $shop بس قائمتهم ما هي مضافة عندنا للحين 😕 جرّب محل ثاني أو قل لي وش تبي.',
        sender: MessageSender.bot,
      );
    }

    // سمّى المحل بلا أصناف — يبي يشوف قائمتهم، فنفتحها على التصفّح.
    if (intent.orderItems.isEmpty) {
      return ChatMessage(
        text: 'هذي قائمة $shop، أضف اللي تبغاه للسلّة:',
        sender: MessageSender.bot,
        requestFlow: RequestFlow(catalog: catalog),
        catalogActions: _catalogActionsFor(index),
      );
    }

    // ولا صنف تطابق: نفتح القائمة على التصفّح بدل ما نوقفه عند رسالة خطأ —
    // هو أصلاً يبي يطلب من هذا المحل.
    if (resolved.foundNothing) {
      final suggestions = resolved.suggestions;
      return ChatMessage(
        text: buildOrderReplyText(shop: shop, resolved: resolved),
        sender: MessageSender.bot,
        orderSuggestions: suggestions.isEmpty ? null : suggestions,
        onAddSuggestion: (suggestion) => _addSuggestion(index, suggestion),
        requestFlow: RequestFlow(catalog: catalog),
        catalogActions: _catalogActionsFor(index),
      );
    }

    final cart = Cart(
      lines: resolved.matched
          .map((m) => CartLine(
                itemType: m.itemType,
                itemId: m.itemId,
                label: m.label,
                detail: m.detail,
                unitPrice: m.unitPrice,
                imageUrl: m.imageUrl,
                quantity: m.quantity,
              ))
          .toList(),
    );

    // لما يكون عندنا بديل قريب نسأل عنه بدل ما نكتفي بـ"ما لقيت": الصنف
    // الناقص صار سؤالاً له جواب بضغطة، لا طريقاً مسدوداً يرجّع المستخدم
    // يتصفّح القائمة كلها بنفسه.
    final suggestions = resolved.suggestions;

    final text = buildOrderReplyText(shop: shop, resolved: resolved);

    return ChatMessage(
      text: text,
      sender: MessageSender.bot,
      orderSuggestions: suggestions.isEmpty ? null : suggestions,
      onAddSuggestion: (suggestion) => _addSuggestion(index, suggestion),
      // مباشرة على المراجعة: هو قال وش يبي، فالخطوة الباقية تأكيد لا تصفّح.
      requestFlow: RequestFlow(
        catalog: catalog,
        cart: cart,
        stage: RequestFlowStage.confirming,
        missingItems: resolved.unmatched,
      ),
      catalogActions: _catalogActionsFor(index),
    );
  }

  /// "قارن لي وين أرخص جبنة": نفس الصنف عند المحلات القريبة، الأرخص أولاً،
  /// وكل محل عليه «اطلبه» — المقارنة خطوة للطلب، مو معلومة تنقرا وتنترك.
  Future<ChatMessage> _resolveCompareMessage(
    QueryIntent intent,
    ({double lat, double lng, bool offerSaveHome}) origin,
    int index,
  ) async {
    // أسعار الإنترنت بالتوازي — قسم تحت المقارنة المحلية، وفشلها قائمة فاضية.
    final webFuture = _webOffersService.fetchPrices(items: intent.orderItems, lat: origin.lat, lng: origin.lng);
    // المقارنة المحلية لو فشلت ما توقف الرد: أسعار الإنترنت تقدر تجاوب
    // لحالها، والخطأ ما يُقال إلا إذا ما عندنا شي غيره.
    var result = const PriceComparisonResult(comparisons: []);
    String? localError;
    try {
      result = await _catalogService.comparePrices(
        items: intent.orderItems,
        lat: origin.lat,
        lng: origin.lng,
        categorySlug: intent.slug,
      );
    } on CatalogException catch (e) {
      localError = e.message;
    } catch (_) {
      localError = 'ما قدرت أقارن الأسعار الحين 😕 حاول مرة ثانية.';
    }

    final webPrices = await webFuture;
    final hasWeb = webPrices.any((c) => c.offers.isNotEmpty);

    final comparisons = result.comparisons;
    final found = comparisons.where((c) => c.offers.isNotEmpty).toList();
    if (found.isEmpty) {
      if (hasWeb) {
        return ChatMessage(
          text: _webOnlyCompareLead(intent.label, webPrices),
          sender: MessageSender.bot,
          understandingIntent: intent,
          webPrices: webPrices,
        );
      }
      if (localError != null) return ChatMessage(text: localError, sender: MessageSender.bot);
      return ChatMessage(
        text: 'ما لقيت ${intent.label} عند المحلات القريبة منك 😕 '
            'جرّب تكتب اسمه بطريقة ثانية، أو قل لي من أي محل تبيه وأجهّز لك الطلب.',
        sender: MessageSender.bot,
        understandingIntent: intent,
      );
    }

    unawaited(_impressionService.trackItems([
      for (final c in found)
        for (final o in c.offers) ImpressionItem(businessId: o.businessId),
    ]));

    final saving = result.splitSaving;
    return ChatMessage(
      text: _compareLead(result),
      sender: MessageSender.bot,
      understandingIntent: intent,
      priceComparisons: comparisons,
      onOrderOffer: (offer) => _orderOffer(
        index,
        offer,
        quantity: comparisons
            .firstWhere((c) => c.offers.contains(offer), orElse: () => comparisons.first)
            .quantity,
      ),
      priceBaskets: result.baskets.isEmpty ? null : result.baskets,
      splitSaving: saving,
      splitShopCount: saving == null ? 0 : result.split!.shopCount,
      onOrderBasket: (basket) => _orderBasket(index, basket),
      webPrices: hasWeb ? webPrices : null,
    );
  }

  /// ما فيه محل قريب مسجّل عنده الصنف، بس له سعر أونلاين: نقولها كذا بالضبط
  /// — الأرخص أونلاين جواب، بس مو من محل يطلب منه MIVO.
  static String _webOnlyCompareLead(String label, List<WebPriceComparison> webPrices) {
    final first = webPrices.firstWhere((c) => c.offers.isNotEmpty);
    final best = first.offers.first;
    return 'ما لقيت $label عند المحلات القريبة المسجّلة عندنا، بس أرخص سعر لقيته أونلاين '
        'عند ${best.store} بـ${money(best.price)} ${best.currencyLabel} 👇 '
        'وإذا تبي تطلب من محل قريب، قل لي وش تبي ومن وين وأجهّزه لك.';
  }

  /// سطر الرد فوق المقارنة: الجواب نفسه أولاً (وين الأرخص وبكم)، ثم الدعوة
  /// للطلب — بطاقة بلا جملة تقول النتيجة تخلّيه يقرأ الجدول ليعرف الجواب.
  ///
  /// لأكثر من صنف الجواب هو المحل اللي عنده القائمة كلها بأقل مجموع: الطلب
  /// من محل واحد بالمرة، فثلاث فائزين متفرّقين ما بيجاوبوا «من وين أطلب؟».
  static String _compareLead(PriceComparisonResult result) {
    final comparisons = result.comparisons;
    if (comparisons.length > 1) {
      final best = result.bestCompleteBasket;
      if (best != null) {
        return 'أرخص محل عنده قائمتك كلها ${best.businessName}، المجموع ${priceLabel(best.total)} 👌 '
            'اضغط «اطلب الكل» وأجهّز لك الطلب، أو اطلب كل صنف لحاله من تحت.';
      }
      if (result.baskets.isNotEmpty) {
        final top = result.baskets.first;
        return 'ما فيه محل قريب عنده قائمتك كلها 😕 أكثر واحد عنده منها ${top.businessName} '
            '(ناقصه ${top.missing.join('، ')}) 👇 أو اطلب كل صنف من المحل اللي يناسبك.';
      }
      return 'قارنت لك الأسعار حولك 👇 اضغط «اطلبه» عند المحل اللي يناسبك وأجهّز لك الطلب.';
    }
    final comparison = comparisons.single;
    final best = comparison.offers.first;
    final price = priceLabel(best.finalPrice);
    if (comparison.offers.length == 1) {
      return 'لقيت ${comparison.requested} عند ${best.businessName} بس، بـ$price 👇 اضغط «اطلبه» وأجهّزه لك.';
    }
    final value = comparison.offers.where((o) => o.bestValue).firstOrNull;
    final valueNote = value == null
        ? ''
        : ' وإذا تبي الأوفر بال${value.unitPricePer}، ${value.businessName} بـ${value.unitPriceLabel}.';
    return 'أرخص ${comparison.requested} حولك عند ${best.businessName} بـ$price 👌$valueNote اضغط «اطلبه» وأجهّز لك الطلب.';
  }

  /// «اطلبه» على محل من المقارنة: يجهّز سلّة فيها الصنف نفسه من هذا المحل،
  /// على خطوة المراجعة — اختار المحل والصنف، فالباقي تأكيد.
  ///
  /// المقارنة تبقى مكانها والسلّة تنزل تحتها: لو غيّر رأيه يرجع يطلب من
  /// محل ثاني بلا ما يعيد السؤال.
  Future<void> _orderOffer(int index, PriceOffer offer, {int quantity = 1}) async {
    if (index >= _messages.length) return;
    setState(() => _messages[index] = _messages[index].copyWith(busyShopId: PriceComparisonCard.offerKey(offer)));

    ChatMessage message;
    try {
      final catalog = await _catalogService.fetchCatalog(offer.businessId);
      final products = catalog.products.where((p) => p.id == offer.productId);
      if (products.isEmpty) {
        // انباع أو انشال من القائمة بين المقارنة والضغط.
        message = ChatMessage(
          text: '${offer.productName} ما عاد متوفر عند ${offer.businessName} 😕 جرّب محل ثاني من المقارنة.',
          sender: MessageSender.bot,
        );
      } else {
        final cartIndex = _messages.length;
        message = ChatMessage(
          text: 'جهّزت لك ${offer.productName} من ${catalog.businessName} 👇 راجع الكمية وأكّد الطلب.',
          sender: MessageSender.bot,
          requestFlow: RequestFlow(
            catalog: catalog,
            cart: Cart(lines: [CartLine.fromProduct(products.first).withQuantity(quantity)]),
            stage: RequestFlowStage.confirming,
          ),
          catalogActions: _catalogActionsFor(cartIndex),
        );
      }
    } on CatalogException catch (e) {
      message = ChatMessage(text: e.message, sender: MessageSender.bot);
    } catch (_) {
      message = ChatMessage(text: 'ما قدرت أجهّز طلبك من ${offer.businessName} الحين 😕', sender: MessageSender.bot);
    }

    if (!mounted) return;
    setState(() {
      _messages[index] = _messages[index].copyWith(clearBusyShop: true);
      _messages.add(message);
    });
    _scrollToBottom();
    unawaited(_saveTranscript());
  }

  /// «اطلب الكل» على سلّة محل من المقارنة: يجهّز سلّة فيها كل أصناف القائمة
  /// اللي عنده، بالكميات المطلوبة، على خطوة المراجعة — مثل «اطلبه» بس للقائمة.
  ///
  /// القائمة تُقرأ من جديد من المحل: صنف انباع بين المقارنة والضغط ينشال
  /// من السلّة ويُقال، بدل ما يرفضه الخادم عند التأكيد.
  Future<void> _orderBasket(int index, BasketOption basket) async {
    if (index >= _messages.length) return;
    setState(() => _messages[index] = _messages[index].copyWith(busyShopId: PriceComparisonCard.basketKey(basket)));

    ChatMessage message;
    try {
      final catalog = await _catalogService.fetchCatalog(basket.businessId);
      final byId = {for (final p in catalog.products) p.id: p};
      final lines = <CartLine>[];
      final gone = <String>[];
      for (final line in basket.lines) {
        final product = byId[line.productId];
        if (product == null) {
          gone.add(line.productName);
        } else {
          lines.add(CartLine.fromProduct(product).withQuantity(line.quantity));
        }
      }

      if (lines.isEmpty) {
        message = ChatMessage(
          text: 'الأصناف ما عادت متوفرة عند ${basket.businessName} 😕 جرّب محل ثاني من المقارنة.',
          sender: MessageSender.bot,
        );
      } else {
        final missing = [...basket.missing, ...gone];
        final cartIndex = _messages.length;
        message = ChatMessage(
          text: missing.isEmpty
              ? 'جهّزت لك قائمتك كلها من ${catalog.businessName} 👇 راجع الكميات وأكّد الطلب.'
              : 'جهّزت لك الموجود من ${catalog.businessName} 👇 ناقصه ${_itemsPhrase(missing)}. راجع وأكّد الطلب.',
          sender: MessageSender.bot,
          requestFlow: RequestFlow(
            catalog: catalog,
            cart: Cart(lines: lines),
            stage: RequestFlowStage.confirming,
            missingItems: missing,
          ),
          catalogActions: _catalogActionsFor(cartIndex),
        );
      }
    } on CatalogException catch (e) {
      message = ChatMessage(text: e.message, sender: MessageSender.bot);
    } catch (_) {
      message = ChatMessage(text: 'ما قدرت أجهّز طلبك من ${basket.businessName} الحين 😕', sender: MessageSender.bot);
    }

    if (!mounted) return;
    setState(() {
      _messages[index] = _messages[index].copyWith(clearBusyShop: true);
      _messages.add(message);
    });
    _scrollToBottom();
    unawaited(_saveTranscript());
  }

  /// رسالة «اختر من وين تطلب» — المحلات مرتّبة بمن عنده طلبك أولاً.
  ChatMessage _shopChoiceMessage(ResolvedOrder resolved, QueryIntent intent, int index) {
    final options = resolved.shopOptions;
    final wanted = intent.orderItems.map((i) => i.name).toList();
    final withAll = options.where((o) => o.hasAll).length;

    // الصدق هنا يوفّر على العميل فتح المحلات وحدة وحدة: إذا ما فيه أحد عنده
    // طلبه نقولها قبل القائمة، لا نتركه يكتشفها بعد ثلاث ضغطات.
    final lead = options.every((o) => o.hasNone)
        ? wanted.isEmpty
            ? 'هذي أقرب ${intent.label} لك — اختر من وين تطلب 👇'
            : 'ما لقيت ${_itemsPhrase(wanted)} في ${intent.label} قريبة منك 😕 بس هذي الأقرب، شوف قوائمهم:'
        : withAll == 0
            ? 'لقيت لك ${intent.label} عندها جزء من طلبك — اختر من وين تطلب 👇'
            : 'لقيت لك ${intent.label} عندها طلبك — اختر من وين تطلب 👇';

    return ChatMessage(
      text: lead,
      sender: MessageSender.bot,
      understandingIntent: intent,
      shopOptions: options,
      onPickShop: (option) => _pickOrderShop(index, option, intent),
    );
  }

  /// ضغط محلاً من القائمة المعروضة: نجهّز طلبه منه ونستبدل رسالة الاختيار
  /// بالسلّة نفسها — بنفس الموضع، فما تتراكم فقاعتان لطلب واحد.
  Future<void> _pickOrderShop(int index, OrderShopOption option, QueryIntent intent) async {
    if (index >= _messages.length) return;
    final busy = _messages[index].copyWith(busyShopId: option.id);
    setState(() => _messages[index] = busy);
    _scrollToBottom();

    ChatMessage message;
    try {
      final resolved = await _catalogService.resolveOrder(
        businessId: option.id,
        items: intent.orderItems,
      );
      message = _orderMessageFor(resolved, intent, index, shopLabel: option.name);
    } on CatalogException catch (e) {
      message = ChatMessage(text: e.message, sender: MessageSender.bot);
    } catch (_) {
      message = ChatMessage(text: 'ما قدرت أجهّز طلبك من ${option.name} الحين 😕', sender: MessageSender.bot);
    }

    // الفقاعة نفسها لا موضعها: تعديل رسالة سابقة أثناء الانتظار يقص
    // المحادثة، والموضع القديم يصير فقاعة ثانية أو خارج القائمة.
    final at = _messages.indexOf(busy);
    if (!mounted || at == -1) return;
    setState(() => _messages[at] = message);
    _scrollToBottom();
    if (_confirmWhenPicked.remove(index)) await _autoConfirm(index);
    unawaited(_saveTranscript());
  }

  /// "كنافة" / "كنافة وأرز بحليب" / "كنافة وأرز بحليب و٢ غيرها" — عربية تُقرأ،
  /// لا قائمة مفصولة بفواصل.
  static String _itemsPhrase(List<String> names) {
    if (names.isEmpty) return '';
    if (names.length == 1) return '"${names.first}"';
    final quoted = names.map((n) => '"$n"').toList();
    return '${quoted.sublist(0, quoted.length - 1).join('، ')} و${quoted.last}';
  }

  /// تعديل موضعي على تدفّق طلبٍ داخل رسالة بعينها — كل أفعال بطاقة المتجر
  /// تمرّ من هنا، فيبقى التحقّق من وجود الرسالة وحالتها في مكان واحد.
  ///
  /// لا [_scrollToBottom] هنا عمداً: إضافة منتج لا تغيّر ارتفاع البطاقة، وقفزُ
  /// المحادثة مع كل ضغطة "أضف" يسحب الشبكة من تحت إصبع المستخدم.
  void _updateFlow(int index, RequestFlow Function(RequestFlow flow) update) {
    if (index >= _messages.length) return;
    final current = _messages[index];
    final flow = current.requestFlow;
    if (flow == null) return;
    setState(() => _messages[index] = current.copyWith(requestFlow: update(flow)));
  }

  /// تفريغ السلّة من المراجعة يعيد المستخدم للتصفّح بدل أن يتركه أمام سلّة
  /// فارغة وزر تأكيد لا يرسل شيئاً.
  void _setCartQuantity(int index, String itemType, String itemId, int quantity) {
    _updateFlow(index, (flow) {
      final cart = flow.cart.setQuantity(itemType, itemId, quantity);
      final backToBrowsing = cart.isEmpty && flow.stage == RequestFlowStage.confirming;
      return flow.copyWith(
        cart: cart,
        stage: backToBrowsing ? RequestFlowStage.browsing : null,
        clearError: true,
      );
    });
  }

  /// يفتح ورقة الدخول من داخل بطاقة الطلب، ويكمل التأكيد تلقائياً عند
  /// نجاحه — الدخول خطوة في الطلب، فلا يُطلب من المستخدم ضغط "أكّد" مرتين.
  Future<void> _signInThenConfirm(int index) async {
    final signedIn = await showAuthSheet(
      context,
      reason: 'سجّل دخولك عشان نوصّل طلبك للمحل باسمك ورقمك.',
    );
    if (!mounted || !signedIn) return;
    await _confirmRequest(index);
  }

  Future<void> _confirmRequest(int index) async {
    if (index >= _messages.length) return;
    final current = _messages[index];
    final flow = current.requestFlow;
    if (flow == null || flow.cart.isEmpty) return;

    // حارس أخير: البطاقة تعرض زر الدخول للزائر أصلاً، لكن الجلسة قد تنتهي
    // بين فتح البطاقة والضغط على "أكّد".
    final customer = AuthStore.instance.customer;
    final token = AuthStore.instance.token;
    if (customer == null || token == null) {
      await _signInThenConfirm(index);
      return;
    }

    var submitting = current.copyWith(
      requestFlow: flow.copyWith(
        stage: RequestFlowStage.submitting,
        customerName: customer.name,
        customerPhone: customer.phone,
        clearError: true,
      ),
    );
    setState(() => _messages[index] = submitting);

    // بعد الانتظار ندوّر على الفقاعة نفسها لا على موضعها: تعديل رسالة
    // سابقة أثناء الإرسال يقص المحادثة، والموضع القديم يصير فقاعة ثانية
    // (أو خارج القائمة).
    void settle(RequestFlow Function(RequestFlow) change) {
      final i = _messages.indexOf(submitting);
      if (i == -1 || _messages[i].requestFlow == null) return;
      setState(() {
        submitting = _messages[i].copyWith(requestFlow: change(_messages[i].requestFlow!));
        _messages[i] = submitting;
      });
    }

    try {
      final noteReached = await _requestService.submitRequest(
        businessId: flow.catalog.businessId,
        token: token,
        items: flow.cart.toRequestItems(),
        clientRef: flow.clientRef,
        note: flow.note,
      );
      unawaited(_placeMemory.rememberOrder(
        businessId: flow.catalog.businessId,
        businessName: flow.catalog.businessName,
        items: [for (final l in flow.cart.lines) RememberedItem(l.label, l.quantity)],
        place: _shownPlace(flow.catalog.businessId),
      ));
      if (!mounted) return;
      settle((f) => f.copyWith(stage: RequestFlowStage.submitted, noteMissed: !noteReached));
      // من هنا نتابع ردّ المحل ونقوله بالمحادثة أول ما يصير.
      _orderWatcher.watch();
    } on RequestException catch (e) {
      if (!mounted) return;
      settle((f) => f.copyWith(stage: RequestFlowStage.confirming, errorMessage: e.message));
    } catch (_) {
      if (!mounted) return;
      settle((f) => f.copyWith(
            stage: RequestFlowStage.confirming,
            errorMessage: 'ما قدرت أرسل طلبك الحين، حاول مرة ثانية.',
          ));
    } finally {
      _scrollToBottom();
      unawaited(_saveTranscript());
    }
  }

  /// زر الحساب في الترويسة: ملف المستخدم إن كان داخلاً، وإلا ورقة الدخول.
  /// الدخول من هنا اختياري تماماً — التطبيق يُفتح ويُستخدم بلا حساب، ولا
  /// يُطلب الحساب إلا عند تأكيد طلب فعلي.
  Future<void> _openAccount() async {
    if (AuthStore.instance.isSignedIn) {
      await showAccountSheet(context);
      return;
    }
    await showAuthSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    // محادثة فارغة (جلسة جديدة أو انقضت صلاحية المحفوظة) = شاشة الهوية
    // والاقتراحات، لا قائمة رسائل فيها فقاعة ترحيب وحيدة.
    final showWelcome = _messages.isEmpty;

    return Scaffold(
      backgroundColor: RicoColors.canvas,
      appBar: ChatHeader(
        elevated: _headerElevated && !showWelcome,
        onOpenFavorites: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const FavoritesScreen()),
        ),
        onOpenAccount: _openAccount,
      ),
      body: Column(
        children: [
          Expanded(
            child: showWelcome
                ? WelcomeHero(onPickSuggestion: _sendQuickReply, weather: _weather)
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.only(top: 14, bottom: 16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final message = _messages[index];
                      final bubble = MessageBubble(
                        message: message,
                        showAvatar: _startsBotGroup(index),
                        // التعديل لرسائل المستخدم وحدها، ومعطّل أثناء انشغال
                        // MIVO — تعديل سؤال وجوابه لسه جاي يترك المحادثة نصّين.
                        onEdit: message.sender == MessageSender.user && !_sending && !_transcribing
                            ? () => _beginEditMessage(message)
                            : null,
                        editing: identical(message, _editingMessage),
                      );
                      if (index != min(_restoredCount, _messages.length) - 1) return bubble;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [bubble, _NewChatDivider(onTap: _sending ? null : _startNewChat)],
                      );
                    },
                  ),
          ),
          if (_visitCheck case final check?)
            VisitCheckCard.place(place: check.place, event: check.event, onAnswer: _answerVisitCheck)
          else if (_professionalCheck case final professional?)
            VisitCheckCard.professional(professional: professional, onAnswer: _answerProfessionalCheck),
          ChatComposer(
            controller: _controller,
            onSend: _handleSend,
            busy: _sending || _transcribing,
            onRecorded: _handleRecorded,
            onMicUnavailable: _handleMicUnavailable,
            editing: _editingMessage != null,
            onCancelEdit: _cancelEditMessage,
            // شريط الاقتراحات يفيد في المحادثة الجارية؛ شاشة الترحيب تعرض
            // اقتراحاتها الخاصة بمساحة أوسع، فلا داعي لتكرارها.
            suggestions: showWelcome ? null : SuggestionRail(onPick: _sendQuickReply),
          ),
        ],
      ),
    );
  }

  /// أول رسالة من MIVO في سلسلة رسائله المتتالية — هي وحدها تحمل صورته، فلا
  /// تتكرر الأيقونة في كل سطر من ردٍّ واحد وصل على عدة فقاعات.
  bool _startsBotGroup(int index) {
    if (_messages[index].sender != MessageSender.bot) return false;
    if (index == 0) return true;
    return _messages[index - 1].sender != MessageSender.bot;
  }
}

/// بين المحادثة الراجعة من آخر مرة والجديدة.
class _NewChatDivider extends StatelessWidget {
  final VoidCallback? onTap;
  const _NewChatDivider({required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            const Expanded(child: Divider(color: RicoColors.hairline)),
            TextButton.icon(
              onPressed: onTap,
              icon: const Icon(Icons.add_comment_outlined, size: 16),
              label: const Text('محادثة جديدة'),
            ),
            const Expanded(child: Divider(color: RicoColors.hairline)),
          ],
        ),
      );
}
