// features/friends/presentation/find_screen.dart
import 'dart:convert';
import 'dart:developer';

import 'package:flutter/services.dart';

import 'package:reacti_app/features/friends/model/get_request_response.dart';
import 'package:reacti_app/features/friends/presentation/widget/add_your_number_prompt.dart';
import 'package:reacti_app/features/profile/model/profile_response.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/analytics/analytics_locator.dart';
import 'package:reacti_app/analytics/events.dart';
import 'package:reacti_app/analytics/permission_analytics.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/common_widget/person_row.dart';
import 'package:reacti_app/common_widget/pill_button.dart';
import 'package:reacti_app/constants/text_font_style.dart';
import 'package:reacti_app/features/invite/data/invite_service.dart';
import 'package:reacti_app/gen/colors.gen.dart';
import 'package:reacti_app/networks/api_access.dart';
import 'package:reacti_app/networks/dio/dio.dart';
import 'package:reacti_app/networks/endpoints.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:share_plus/share_plus.dart';
// Prefixed: permission_handler also exports a `PermissionStatus` enum, which
// would clash with flutter_contacts'. We use it only for a silent status check
// (no OS prompt), so the user can decline before any dialog appears.
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:url_launcher/url_launcher.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';

/// A screen that lists the device's phone contacts so the user can invite
/// them to the app.
///
/// Requests the contacts permission, loads contacts in pages as the user
/// scrolls, and renders each contact with an "Invite" action./// Whether a contact called [name] with [phones] matches [query].
///
/// Matches on name or number, anywhere in the string — someone searching for a
/// friend by surname or by the last digits they remember should find them.
/// Digits are compared with the formatting stripped from BOTH sides, so
/// "0501234567" finds a contact saved as "(050) 123-4567".
///
/// [query] is expected already trimmed and lower-cased; an empty one matches
/// everything, so the caller can pass through unfiltered.
///
/// Pure so the matching is testable without the OS or a Contact object.
bool contactMatchesQuery(String name, Iterable<String> phones, String query) {
  if (query.isEmpty) return true;
  if (name.toLowerCase().contains(query)) return true;

  final digits = query.replaceAll(RegExp(r'\D+'), '');
  if (digits.isEmpty) return false;
  return phones.any((p) => p.replaceAll(RegExp(r'\D+'), '').contains(digits));
}

/// Whether the only remaining way to change [status] is the Settings app.
///
/// iOS shows its contacts dialog exactly once. After a refusal `request()`
/// returns instantly with no dialog, so a "Find friends" button can never work
/// again — which is why a screen offering only that (or only Refresh) is a dead
/// end, and why these states offer Settings instead.
///
/// Pure so the branch is testable without the OS.
bool needsSettingsTrip(ph.PermissionStatus status) =>
    status.isPermanentlyDenied || status.isRestricted;

/// Whether [status] permits reading the phonebook.
///
/// iOS 18 added *limited* contacts access — the user shares some contacts
/// rather than all — and that is still a yes. Treating it as a no would drop
/// those users onto the "share your contacts" screen forever, having already
/// shared some.
///
/// Pure so the branch is testable without the OS.
bool canReadContacts(ph.PermissionStatus status) =>
    status.isGranted || status.isLimited;

class FindScreen extends StatefulWidget {
  /// Creates the contact-finding screen.
  const FindScreen({super.key, this.query = ''});

  /// Live text from the search bar above this tab, or empty for no filter.
  ///
  /// Owned by the parent because the field lives in the app bar, outside this
  /// screen — and because the bar has to say "Search user.." on the Friends tab
  /// and "Search contact.." here.
  final String query;

  @override
  State<FindScreen> createState() => _FindScreenState();
}

/// State for [FindScreen]: holds the loaded contacts and drives the lazy,
/// scroll-triggered pagination of the list.
class _FindScreenState extends State<FindScreen> with WidgetsBindingObserver {
  /// Every contact fetched from the device, before pagination.
  List<Contact> _allContacts = [];

  /// The subset of [_allContacts] currently rendered in the list.
  List<Contact> _displayedContacts = [];

  /// The rows to render: the paged list, or every match while searching.
  ///
  /// Pagination is bypassed for a search on purpose. Paging exists so a
  /// four-thousand-contact phonebook does not build at once; a filtered result
  /// is small, and paging it would hide matches below a scroll the user has no
  /// reason to expect.
  List<Contact> get _visibleContacts {
    final q = widget.query.trim().toLowerCase();
    if (q.isEmpty) return _displayedContacts;
    return _allContacts
        .where(
          (c) => contactMatchesQuery(
            c.displayName ?? '',
            c.phones.map((p) => p.number).whereType<String>(),
            q,
          ),
        )
        .toList();
  }

  /// Whether a search is narrowing the list right now.
  bool get _isSearching => widget.query.trim().isNotEmpty;

  /// Whether the initial contact load is still in progress.
  bool _loading = true;

  /// Whether the contacts permission was refused by the user.
  bool _permissionDenied = false;

  /// Whether contacts permission has been granted and contacts loaded.
  bool _granted = false;

  /// The OS's own answer, kept so the copy can tell the user the truth: iOS
  /// asks once and then decides on its own, and the difference between "not
  /// asked yet", "said no" and "shared only some" is the difference between a
  /// button that works and a button that cannot.
  ph.PermissionStatus _status = ph.PermissionStatus.denied;

  /// Whether the user previously tapped "Not now" on the priming prompt.
  bool _skipped = false;

  /// Whether a "load more" page fetch is currently running.
  bool _loadingMore = false;

  /// Whether more contacts remain to be paged in.
  bool _hasMoreContacts = true;

  // Pagination variables
  /// Number of contacts revealed per page.
  final int _pageSize = 15; // Number of contacts to load per page

  /// The number of pages already revealed.
  int _currentPage = 0;

  /// Controller used to detect when the list is scrolled near its end.
  final ScrollController _scrollController = ScrollController();

  /// Registered Reacti users keyed by normalized phone, from `find-contacts`.
  /// Absent phone → the contact is not on Reacti (→ Invite).
  final Map<String, _Match> _matchByPhone = {};

  /// Normalized phones the user has already invited (persisted → stays
  /// "Invited" across reopens).
  Set<String> _invited = {};

  /// User ids a friend request was sent to this session (→ "Requested").
  final Set<int> _requested = {};

  /// The caller's invite code, minted once up front so tapping Invite opens the
  /// share sheet instantly (no network on the tap).
  String? _inviteCode;

  /// Wires up the scroll listener and decides the initial state.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _invited = _readInvited();
    _setupScrollController();
    _init();
  }

  /// Loads the persisted set of invited phone keys from GetStorage.
  Set<String> _readInvited() {
    final raw = appData.read(kKeyInvitedContacts);
    if (raw is List) return raw.map((e) => e.toString()).toSet();
    return {};
  }

  /// When the user returns from the iOS Settings page (where they may have just
  /// enabled Contacts), re-check the permission and load the list — otherwise
  /// the screen stays stuck on "Grant Permission".
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_granted) {
      _recheckPermission();
    }
  }

  /// On resume, try to read contacts (ground truth, no prompt). If it succeeds
  /// the user enabled permission in Settings while away, so the list loads.
  Future<void> _recheckPermission() async {
    if (_granted) return;
    await _fetchContacts();
  }

  /// Picks the initial state without ever prompting the OS.
  ///
  /// If contacts permission was already granted, loads the list as before.
  /// Otherwise shows the priming intro (no dialog), so the user can decline.
  /// [_skipped] restores the compact variant for users who skipped earlier.
  Future<void> _init() async {
    _skipped = appData.read(kKeyContactsSkipped) == true;
    _status = await ph.Permission.contacts.status;
    // A user who turned contacts off in the app stays off even though iOS still
    // says yes — otherwise "stop sharing" would silently undo itself on the
    // next visit. Tapping Find friends clears it.
    if (!_skipped && canReadContacts(_status)) {
      await _fetchContacts();
    } else if (mounted) {
      setState(() => _loading = false);
    }
  }

  /// Requests contacts permission and loads the list.
  ///
  /// The only place the OS dialog is triggered. iOS shows the contacts dialog
  /// only once — after the user has denied it, `request()` returns immediately
  /// with no dialog. So when permission is permanently denied we send the user
  /// to the app's Settings page (otherwise "Grant Permission" did nothing).
  Future<void> _requestAndLoad() async {
    // Asking is opting back in: clear the app's own opt-out, or a user who
    // turned contacts off would tap Find friends and land straight back on the
    // screen they were trying to leave.
    appData.remove(kKeyContactsSkipped);
    setState(() {
      _skipped = false;
      _loading = true;
    });

    // 1) Ground truth first: if permission is already granted (e.g. the user
    //    just enabled it in Settings), this loads with no prompt — and fixes the
    //    "Grant Permission keeps bouncing to Settings even after granting" bug.
    if (await _fetchContacts()) return;

    // 2) Not granted — ask. iOS shows the dialog only once; afterwards request()
    //    returns permanentlyDenied with no dialog, so route to Settings.
    final status = await ph.Permission.contacts.request();
    trackPermissionStatus(Permissions.contacts, status);
    _status = status;
    if (canReadContacts(status)) {
      await _fetchContacts();
      return;
    }
    // Deliberately NOT jumping to Settings here any more. iOS returns from
    // request() instantly with no dialog once it has an answer, so the jump
    // happened with no explanation — the user tapped "Find friends" and got
    // dropped into Settings with no idea why or what to change. The state
    // below says what happened and offers the trip as a choice.
    if (mounted) {
      setState(() {
        _permissionDenied = true;
        _loading = false;
      });
    }
  }

  /// Stops using contacts without touching the OS permission.
  ///
  /// The other half of what Achia asked for: choosing not to share has to be
  /// reversible in both directions. iOS permission is Apple's to grant, and an
  /// app cannot revoke its own — so this is the app forgetting the phonebook,
  /// and it says as much rather than implying Reacti has switched something off
  /// at the system level.
  void _stopUsingContacts() {
    appData.write(kKeyContactsSkipped, true);
    setState(() {
      _skipped = true;
      _granted = false;
      _allContacts = [];
      _displayedContacts = [];
      _currentPage = 0;
      _hasMoreContacts = true;
    });
  }

  /// Opens this app's page in iOS Settings, then reloads on return.
  ///
  /// The only route left once iOS has an answer: it will not show its dialog a
  /// second time, so Settings is where the switch lives — including the iOS 18
  /// "Limited Access" list, which is why a granted-but-empty phonebook needs
  /// this too.
  Future<void> _openSettings() async {
    await ph.openAppSettings();
    // The resume hook re-checks on return, so nothing else to do here.
  }

  /// Records that the user declined the contacts prompt for now.
  ///
  /// Persists the skip so later launches don't re-show the full priming copy;
  /// the manual "Find friends" action stays available.
  void _skipContacts() {
    appData.write(kKeyContactsSkipped, true);
    setState(() => _skipped = true);
  }

  /// Attaches a listener that triggers [_loadMoreContacts] once the user
  /// scrolls within 100 logical pixels of the bottom of the list.
  void _setupScrollController() {
    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
          _scrollController.position.maxScrollExtent - 100.h) {
        _loadMoreContacts();
      }
    });
  }

  /// Fetches all device contacts (permission already granted) and reveals the
  /// first page.
  ///
  /// On success [_allContacts] is populated and page one is shown via
  /// [_loadFirstPage]. Any error is logged and clears the loading flag so the
  /// UI does not hang. Permission is handled by [_requestAndLoad] / [_init].
  /// Returns `true` when contacts were read (permission is really granted),
  /// and never prompts — so it doubles as the ground-truth check when the user
  /// comes back from Settings having just allowed access.
  Future<bool> _fetchContacts() async {
    try {
      // Ask the OS outright rather than inferring permission from the call
      // below succeeding. `FlutterContacts.getAll()` returns an EMPTY LIST
      // instead of throwing when access is denied on iOS, so "you said no" and
      // "your phonebook is empty" were indistinguishable: the screen latched
      // _granted = true, showed "No Contacts Found" forever, and Refresh did
      // nothing because _requestAndLoad's first step saw a successful fetch and
      // returned before it could ever ask again. There was then no way back to
      // sharing contacts short of reinstalling.
      //
      // Read live each time, so returning from Settings having just granted
      // access picks it up (that is what the resume hook re-runs).
      final status = await ph.Permission.contacts.status;
      _status = status;
      if (!canReadContacts(status)) return false;

      final contacts = await FlutterContacts.getAll(
        properties: {ContactProperty.name, ContactProperty.phone},
      );

      if (!mounted) return true;
      setState(() {
        _granted = true;
        _permissionDenied = false;
        _allContacts = contacts;
        _loadFirstPage();
        _loading = false;
      });
      // Fire-and-forget: match the contacts against registered users so each
      // row can show Friend / Add friend / Invite. Failure just leaves
      // everyone as "Invite" — never blocks the list.
      _matchContacts();
      _ensureInviteCode();
      return true;
    } catch (e) {
      log('Error loading contacts: $e');
      return false;
    }
  }

  /// Reveals the first [_pageSize] contacts from [_allContacts].
  ///
  /// Also updates [_currentPage] and [_hasMoreContacts] so subsequent
  /// pagination starts from the correct offset.
  void _loadFirstPage() {
    final endIndex =
        _allContacts.length > _pageSize ? _pageSize : _allContacts.length;

    _displayedContacts = _allContacts.sublist(0, endIndex);
    _currentPage = 1;
    _hasMoreContacts = _allContacts.length > _pageSize;
  }

  /// Appends the next page of contacts to [_displayedContacts].
  ///
  /// Returns immediately if a fetch is already running or no contacts remain.
  /// A short artificial delay is used to make the loading indicator visible.
  Future<void> _loadMoreContacts() async {
    if (_loadingMore || !_hasMoreContacts) return;

    setState(() {
      _loadingMore = true;
    });

    // Simulate loading delay for better UX
    await Future.delayed(const Duration(milliseconds: 500));

    final startIndex = _currentPage * _pageSize;
    if (startIndex >= _allContacts.length) {
      setState(() {
        _loadingMore = false;
        _hasMoreContacts = false;
      });
      return;
    }

    final endIndex =
        (startIndex + _pageSize) < _allContacts.length
            ? (startIndex + _pageSize)
            : _allContacts.length;

    final newContacts = _allContacts.sublist(startIndex, endIndex);

    setState(() {
      _displayedContacts.addAll(newContacts);
      _currentPage++;
      _loadingMore = false;
      _hasMoreContacts = endIndex < _allContacts.length;
    });
  }

  /// Resets all pagination state and reloads contacts from scratch.
  ///
  /// Invoked by the pull-to-refresh gesture and the empty/error retry
  /// buttons.
  Future<void> _refreshContacts() async {
    setState(() {
      _loading = true;
      _displayedContacts.clear();
      _currentPage = 0;
      _hasMoreContacts = true;
    });
    _requestAndLoad();
  }

  /// Formats a raw phone [number] for display.
  ///
  /// Strips non-digit characters and, when exactly ten digits remain,
  /// returns a `(XXX) XXX-XXXX` string; otherwise returns the original input.
  String _formatPhoneNumber(String number) {
    final cleaned = number.replaceAll(RegExp(r'\D+'), '');
    if (cleaned.length == 10) {
      return '(${cleaned.substring(0, 3)}) ${cleaned.substring(3, 6)}-${cleaned.substring(6)}';
    }
    return number;
  }

  /// Normalizes a phone the same way the backend does (`+<digits>`) so a
  /// device contact and a matched user compare equal.
  String _normalizePhone(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    final noPlus = cleaned.replaceFirst(RegExp(r'^\++'), '');
    return '+$noPlus';
  }

  /// Uploads all contact numbers and records which map to registered users
  /// (with friend status), keyed by normalized phone.
  ///
  /// ponytail: the backend paginates matches at 15, so only the first page is
  /// reflected; unmatched contacts safely fall back to "Invite". Raise the
  /// server page size / page through here if a user has >15 contacts on Reacti.
  Future<void> _matchContacts() async {
    final numbers = <String>{};
    for (final c in _allContacts) {
      for (final p in c.phones) {
        if (p.number.trim().isNotEmpty) numbers.add(p.number);
      }
    }
    if (numbers.isEmpty) return;

    try {
      final res = await postHttp(EndPoints.findContacts(), {
        'contacts': numbers.toList(),
      });
      if (res.statusCode != 200) return;

      final decoded = json.decode(json.encode(res.data));
      final data = decoded['data'];
      final list =
          data is Map
              ? (data['data'] as List? ?? [])
              : (data is List ? data : []);

      final map = <String, _Match>{};
      for (final u in list) {
        final phone = (u['phone'] ?? '').toString();
        if (phone.isEmpty) continue;
        map[_normalizePhone(phone)] = _Match(
          userId: u['id'] as int,
          isFriend: u['is_friend'] == true || u['is_friend'] == 1,
        );
      }

      if (!mounted) return;
      setState(() {
        _matchByPhone
          ..clear()
          ..addAll(map);
      });
      await _loadRequested();
    } catch (e) {
      log('Contact match failed: $e');
    }
  }

  /// Marks the people a friend request already went to as "Requested".
  ///
  /// The match answer only says who is a friend, so a request sent earlier
  /// showed "Add friend" again after leaving the tab.
  // ponytail: reads the first page of sent requests; page through it if
  // someone keeps more open requests than one page holds.
  Future<void> _loadRequested() async {
    if (!await getSentRequestRx.getSentRequestList()) return;
    final GetRequestResponse? sent = getSentRequestRx.dataFetcher.valueOrNull;
    if (!mounted) return;
    setState(() {
      for (final request in sent?.data?.requests ?? <Request>[]) {
        final id = request.person?.id;
        if (id != null) _requested.add(id);
      }
    });
  }

  /// The Friend / Add friend / Requested / Invited / Invite state of [contact].
  _ContactState _stateFor(Contact contact) {
    _Match? match;
    var invited = false;
    for (final p in contact.phones) {
      final key = _normalizePhone(p.number);
      if (_invited.contains(key)) invited = true;
      match ??= _matchByPhone[key];
    }
    if (match != null) {
      if (match.isFriend) return _ContactState.friend;
      if (_requested.contains(match.userId)) return _ContactState.requested;
      return _ContactState.addFriend;
    }
    return invited ? _ContactState.invited : _ContactState.invite;
  }

  /// The current user's first name (the inviter), for the share message.
  String _myFirstName() {
    final full =
        getProfileRx.dataFetcher.valueOrNull?.data?.fullName?.trim() ?? '';
    final first = full.isEmpty ? '' : full.split(' ').first;
    return first.isNotEmpty ? first : 'A friend';
  }

  /// Sends a friend request to a matched contact, flipping it to "Requested".
  Future<void> _addFriend(int userId) async {
    setState(() => _requested.add(userId));
    final ok = await sendRequestRx.sendRequest(id: userId);
    if (!ok && mounted) {
      setState(() => _requested.remove(userId));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't send request. Try again.")),
      );
    }
  }

  /// Mints the caller's invite code once (best-effort, time-boxed) and caches
  /// it so tapping Invite never has to wait on the network.
  Future<void> _ensureInviteCode() async {
    if (_inviteCode != null) return;
    try {
      _inviteCode = await InviteService.instance.mintCode().timeout(
        const Duration(seconds: 8),
      );
    } catch (_) {
      // Leave null — _invite falls back to a plain link so sharing still works.
    }
  }

  /// The prepared invite message (inviter name + coded link). Call
  /// [_ensureInviteCode] first so the link carries the code.
  String _inviteMessage() {
    final code = _inviteCode;
    final link =
        code != null
            ? InviteService.instance.linkFor(code)
            : InviteService.instance.siteRoot;
    return '${_myFirstName()} invited you to Reacti!\n'
        "Send photos and videos and see each other's genuine first reactions.\n"
        'Get Reacti: $link';
  }

  /// General "Invite friends": opens the iOS share sheet (send via any app to
  /// anyone). Not tied to a contact, so it marks nothing "Invited".
  Future<void> _shareInviteGeneral(Rect origin) async {
    await _ensureInviteCode();
    final message = _inviteMessage();
    try {
      await Share.share(message, sharePositionOrigin: origin);
    } catch (e) {
      log('Share failed: $e');
      await Clipboard.setData(ClipboardData(text: message));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invite copied. Paste it to a friend')),
        );
      }
    }
  }

  /// Per-contact invite: opens WhatsApp straight to [contact] with the message
  /// pre-filled. Falls back to the share sheet when WhatsApp isn't available so
  /// it never dead-ends. Marks the contact "Invited" (persisted).
  Future<void> _inviteViaWhatsApp(Contact contact, Rect origin) async {
    await _ensureInviteCode();
    final message = _inviteMessage();
    final number = _whatsappNumber(contact);

    var opened = false;
    if (number != null) {
      final wa = Uri.parse(
        'whatsapp://send?phone=$number&text=${Uri.encodeComponent(message)}',
      );
      try {
        if (await canLaunchUrl(wa)) {
          opened = await launchUrl(wa, mode: LaunchMode.externalApplication);
        }
      } catch (e) {
        log('WhatsApp launch failed: $e');
      }
    }

    if (!opened) {
      // No WhatsApp (or an unusable number) → the generic share sheet.
      try {
        await Share.share(message, sharePositionOrigin: origin);
      } catch (_) {
        await Clipboard.setData(ClipboardData(text: message));
      }
    }

    analytics.track(Events.inviteShared, const {});
    if (!mounted) return;
    setState(() {
      for (final p in contact.phones) {
        _invited.add(_normalizePhone(p.number));
      }
    });
    appData.write(kKeyInvitedContacts, _invited.toList());
  }

  /// A contact's first phone as WhatsApp international digits (no +/separators).
  /// Numbers already in `+`/`00` international form pass through; local numbers
  /// starting with 0 are assumed Israeli (+972). Null when there's no number.
  ///
  /// ponytail: single-country assumption (IL). Swap in a phone-number library
  /// if invites need to work across countries.
  String? _whatsappNumber(Contact contact) {
    if (contact.phones.isEmpty) return null;
    var n = contact.phones.first.number.replaceAll(RegExp(r'[^0-9+]'), '');
    if (n.startsWith('00')) n = '+${n.substring(2)}';
    if (n.startsWith('+')) return n.substring(1);
    if (n.startsWith('0')) return '972${n.substring(1)}';
    return n.isEmpty ? null : n;
  }

  /// Builds a single list row for [contact] at the given [index].
  ///
  /// A [PersonRow] with the name's initial as the avatar, the contact name, a
  /// formatted phone number (or a fallback label), and a state-appropriate
  /// action (Friend / Add friend / Requested / Invited / Invite).
  Widget _buildContactItem(Contact contact, int index) {
    final name = contact.displayName ?? '';
    return PersonRow(
      name: name.isEmpty ? 'Unknown' : name,
      handle:
          contact.phones.isNotEmpty
              ? _formatPhoneNumber(contact.phones.first.number)
              : 'No phone number',
      trailing: _buildContactAction(contact),
    );
  }

  /// The trailing action for [contact], driven by its match/invite state:
  /// a lime pill for something to do, grey text for something already done.
  Widget _buildContactAction(Contact contact) {
    switch (_stateFor(contact)) {
      case _ContactState.friend:
        return _doneLabel('Friend');
      case _ContactState.requested:
        return _doneLabel('Requested');
      case _ContactState.invited:
        return _doneLabel('Invited');
      case _ContactState.addFriend:
        final match = _matchFor(contact)!;
        return _actionPill('Add friend', (_) => _addFriend(match.userId));
      case _ContactState.invite:
        // Grey, not lime: the list's one lime action is "Invite friends"
        // above it, and a lime pill on every row made lime mean nothing.
        return _actionPill(
          'Invite',
          (origin) => _inviteViaWhatsApp(contact, origin),
          quiet: true,
        );
    }
  }

  /// Grey text for a contact state that needs nothing more from the user.
  Widget _doneLabel(String label) => Text(
    label,
    style: TextStyle(fontSize: 14.sp, color: context.reacti.textSecondary),
  );

  /// Returns the registered match for [contact], if any.
  _Match? _matchFor(Contact contact) {
    for (final p in contact.phones) {
      final m = _matchByPhone[_normalizePhone(p.number)];
      if (m != null) return m;
    }
    return null;
  }

  /// A tappable action pill: lime for "Add friend", grey ([quiet]) for
  /// "Invite".
  Widget _actionPill(
    String label,
    void Function(Rect origin) onTap, {
    bool quiet = false,
  }) {
    // Builder so we can read THIS pill's RenderBox for the share-sheet origin
    // (iOS requires a non-zero sharePositionOrigin or it throws).
    return Builder(
      builder: (pillContext) {
        void tap() => onTap(_originOf(pillContext));
        return quiet
            ? PillButton.quiet(label: label, onPressed: tap)
            : PillButton.primary(label: label, onPressed: tap);
      },
    );
  }

  /// The global-coordinate rect of [ctx]'s widget, for the iOS share-sheet
  /// anchor. Falls back to a tiny non-zero rect so the call never asserts.
  Rect _originOf(BuildContext ctx) {
    final box = ctx.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      return box.localToGlobal(Offset.zero) & box.size;
    }
    return const Rect.fromLTWH(0, 0, 1, 1);
  }

  /// Builds the contacts priming prompt shown before any OS permission ask.
  ///
  /// Offers a primary "Find friends" action (the only trigger for the OS
  /// dialog) and a secondary "Not now". After a skip, only the compact manual
  /// action remains, so the tab stays usable without nagging. Layout is
  /// centered and direction-agnostic, so it reads correctly in RTL.
  Widget _buildContactsIntro() {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 24.w),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.contacts_outlined, size: 64.r, color: AppColors.c666666),
            SizedBox(height: 16.h),
            Text(
              'Find friends from your contacts',
              textAlign: TextAlign.center,
              style: TextFontStyle.headline16w500C333333Poppins.copyWith(
                color: context.reacti.textPrimary,
              ),
            ),
            if (!_skipped) ...[
              SizedBox(height: 8.h),
              Text(
                'See which of your contacts are already on Reacti.',
                textAlign: TextAlign.center,
                style: TextFontStyle.headline14w400C666666Poppins,
              ),
              SizedBox(height: 8.h),
              // Reassurance: the backend only matches uploaded numbers
              // against registered users in-memory and never persists them
              // (FriendService::findContacts). Keep this claim accurate if
              // that ever changes.
              Text(
                "We only use your contacts to find friends on Reacti. We don't store them.",
                textAlign: TextAlign.center,
                style: TextFontStyle.headline14w400C666666Poppins,
              ),
            ],
            SizedBox(height: 16.h),
            ElevatedButton(
              onPressed: _requestAndLoad,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.allPrimaryColor,
              ),
              child: Text(
                'Find friends',
                style: TextFontStyle.headline14w600C333333Poppins,
              ),
            ),
            // Someone who turned contacts off in the app AND refused iOS needs
            // this: Find friends cannot re-open a dialog iOS will not show.
            if (needsSettingsTrip(_status))
              TextButton(
                onPressed: _openSettings,
                child: const Text('Open Settings'),
              ),
            if (!_skipped) ...[
              SizedBox(height: 8.h),
              TextButton(
                onPressed: _skipContacts,
                child: Text(
                  'Not now',
                  style: TextFontStyle.headline14w400C666666Poppins,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Builds the spinner shown at the bottom of the list while more contacts
  /// are being paged in.
  Widget _buildLoadingIndicator() {
    return Container(
      padding: EdgeInsets.symmetric(vertical: 16.h),
      child: Center(
        child: SizedBox(
          width: 24.w,
          height: 24.h,
          child: CircularProgressIndicator(
            strokeWidth: 2.0,
            color: context.reacti.brandAccent,
          ),
        ),
      ),
    );
  }

  /// Builds the "No more contacts" footer shown once every contact has been
  /// revealed.
  Widget _buildEndOfListIndicator() {
    return Container(
      padding: EdgeInsets.symmetric(vertical: 16.h),
      child: Center(
        child: Text(
          'No more contacts',
          style: TextFontStyle.headline14w400C666666Poppins,
        ),
      ),
    );
  }

  /// Shown when a search matches none of the loaded contacts.
  ///
  /// Scrollable so pull-to-refresh still works from here, and so it does not
  /// read as a frozen screen.
  Widget _buildNoMatches() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: 80.h),
        Center(
          child: Text(
            'No contacts match "${widget.query.trim()}"',
            textAlign: TextAlign.center,
            style: TextFontStyle.headline14w400C666666Poppins,
          ),
        ),
      ],
    );
  }

  /// A centred icon + title + explanation with one or two actions.
  ///
  /// Every "we can't show you contacts" state now shares this shape, because
  /// each of them needs the same thing the old ones lacked: a way out. iOS asks
  /// for contacts exactly once, so an app that has been refused cannot ask
  /// again — leaving a screen with nothing but a Refresh button that can never
  /// work.
  Widget _buildContactsMessage({
    required String title,
    required String body,
    required String actionLabel,
    required VoidCallback onAction,
    String? secondaryLabel,
    VoidCallback? onSecondary,
  }) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 24.w),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.contacts_outlined, size: 64.r, color: AppColors.c666666),
            SizedBox(height: 16.h),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextFontStyle.headline16w500C333333Poppins.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            SizedBox(height: 8.h),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextFontStyle.headline14w400C666666Poppins,
            ),
            SizedBox(height: 16.h),
            ElevatedButton(
              onPressed: onAction,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.allPrimaryColor,
              ),
              child: Text(
                actionLabel,
                style: TextFontStyle.headline14w600C333333Poppins,
              ),
            ),
            if (secondaryLabel != null && onSecondary != null)
              TextButton(onPressed: onSecondary, child: Text(secondaryLabel)),
          ],
        ),
      ),
    );
  }

  /// The "add your number" line, shown only while the profile has no number.
  ///
  /// Listens to the profile so the line goes away as soon as Edit Profile
  /// saves a number and reloads it.
  Widget _buildPhonePrompt() {
    return StreamBuilder(
      stream: getProfileRx.getProfileStream,
      builder: (context, _) {
        final ProfileResponse? profile = getProfileRx.dataFetcher.valueOrNull;
        if (!shouldAskForPhone(profile)) return const SizedBox.shrink();
        return AddYourNumberPrompt(
          onTap: () => NavigationService.navigateTo(Routes.editProfileRoute),
        );
      },
    );
  }

  /// Renders the screen, switching between the loading spinner, the
  /// permission-denied prompt, the empty-state view, and the paginated
  /// contact list depending on the current state.
  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Center(
        child: CircularProgressIndicator(color: context.reacti.brandAccent),
      );
    }

    if (_permissionDenied) {
      return _buildContactsMessage(
        title: 'Contacts are turned off',
        body:
            'Your phone only asks once, so Reacti can no longer show you the '
            'permission dialog. You can switch Contacts on for Reacti in '
            'Settings, and turn it back off there whenever you like.',
        actionLabel: 'Open Settings',
        onAction: _openSettings,
      );
    }

    if (!_granted) {
      // iOS has already been asked and said no: "Find friends" would call
      // request(), get an instant refusal with no dialog, and look broken.
      // Send them where the switch actually is instead.
      if (!_skipped && needsSettingsTrip(_status)) {
        return _buildContactsMessage(
          title: 'Contacts are turned off',
          body:
              'Your phone only asks once, so Reacti cannot show you the permission '
              'dialog again. Switch Contacts on for Reacti in Settings, and '
              'off again there whenever you want.',
          actionLabel: 'Open Settings',
          onAction: _openSettings,
        );
      }
      return _buildContactsIntro();
    }

    if (_allContacts.isEmpty) {
      // Granted, and still nothing. Almost always iOS 18 "Limited Access" with
      // nothing (or nothing useful) selected — which no amount of refreshing
      // can change, because the list Reacti is allowed to see really is empty.
      // Settings is the only place that selection can be widened, so Refresh
      // alone left the user stuck here.
      final limited = _status.isLimited;
      return RefreshIndicator(
        onRefresh: _refreshContacts,
        color: AppColors.allPrimaryColor,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(
            height: MediaQuery.of(context).size.height,
            child: _buildContactsMessage(
              title:
                  limited
                      ? "Reacti can only see some of your contacts"
                      : 'No contacts to show',
              body:
                  limited
                      ? 'You chose to share a limited selection, and none of '
                          'them are here. You can change which contacts Reacti '
                          'sees in Settings.'
                      : "Nothing in your phonebook is visible to Reacti. If "
                          'that looks wrong, check Contacts for Reacti in '
                          'Settings.',
              actionLabel: 'Open Settings',
              onAction: _openSettings,
              secondaryLabel: 'Stop using contacts',
              onSecondary: _stopUsingContacts,
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        _buildInviteFriendsButton(),
        _buildPhonePrompt(),
        // The other direction: having shared, you can stop. iOS permission is
        // Apple's to grant and an app cannot revoke its own, so this makes
        // Reacti forget the phonebook and says exactly that — no pretending a
        // system switch was flipped.
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: EdgeInsets.only(right: 16.w),
            child: TextButton(
              onPressed: _stopUsingContacts,
              child: Text(
                'Stop using contacts',
                style: TextFontStyle.headline14w400C666666Poppins,
              ),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refreshContacts,
            color: AppColors.allPrimaryColor,
            child: Builder(
              builder: (context) {
                final rows = _visibleContacts;
                if (_isSearching && rows.isEmpty) {
                  return _buildNoMatches();
                }
                // No paging footer while searching: every match is already on
                // screen, so a "loading more" spinner would be a lie.
                final footer = _isSearching ? 0 : 1;
                return ListView.builder(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: rows.length + footer,
                  itemBuilder: (context, index) {
                    if (index == rows.length) {
                      if (_loadingMore || _hasMoreContacts) {
                        return _buildLoadingIndicator();
                      }
                      return _buildEndOfListIndicator();
                    }
                    return _buildContactItem(rows[index], index);
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  /// The general "Invite friends" button — opens the share sheet to send the
  /// invite via any app to anyone (not tied to a specific contact).
  Widget _buildInviteFriendsButton() {
    return Builder(
      builder:
          (btnContext) => Padding(
            padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 4.h),
            child: SizedBox(
              width: double.infinity,
              child: TourMark(
                markKey: FirstRunTour.inviteKey,
                // Fires when this button is on screen, which is only once the
                // contacts have loaded — not when the tab was opened.
                showOnceKey: kKeyTourInviteSeen,
                title: "Nobody here yet?",
                description:
                    "Invite anyone. They can try Reacti before installing.",
                child: ElevatedButton.icon(
                  onPressed: () => _shareInviteGeneral(_originOf(btnContext)),
                  icon: Icon(Icons.ios_share, size: 18.sp),
                  label: const Text('Invite friends'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.allPrimaryColor,
                    foregroundColor: AppColors.c000000,
                    padding: EdgeInsets.symmetric(vertical: 12.h),
                  ),
                ),
              ),
            ),
          ),
    );
  }

  /// Releases the [_scrollController] when the screen is removed.
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.dispose();
    super.dispose();
  }
}

/// A registered Reacti user matched from a device contact.
class _Match {
  /// The matched user's id.
  final int userId;

  /// Whether the matched user is already a friend.
  final bool isFriend;

  const _Match({required this.userId, required this.isFriend});
}

/// The action a contact row offers, by match/invite state.
enum _ContactState {
  /// On Reacti and already a friend — no action.
  friend,

  /// On Reacti, not a friend — offer "Add friend".
  addFriend,

  /// On Reacti, a friend request was just sent — "Requested".
  requested,

  /// Not on Reacti — offer "Invite".
  invite,

  /// Not on Reacti and already invited this session/before — "Invited".
  invited,
}
