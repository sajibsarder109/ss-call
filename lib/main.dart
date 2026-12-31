import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'call_logic.dart';
import 'update_checker.dart';

const _native = MethodChannel('ss_call/native');
const kTeal = Color(0xFF0B7285);
const kBlue = Color(0xFF1971C2);
const kGreen = Color(0xFF0CA678);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SsCallApp());
}

class SsCallApp extends StatelessWidget {
  const SsCallApp({super.key});
  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: kTeal);
    return MaterialApp(
      title: 'SS Call',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          filled: true,
        ),
        cardTheme: CardThemeData(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  bool _loaded = false;
  String _name = '';
  String _serverId = kCallServers.first.id;
  List<RecentCall> _recents = const [];
  final _nameCtrl = TextEditingController();
  final _joinCtrl = TextEditingController();

  CallServer get _server => serverById(_serverId);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _joinCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _name = prefs.getString('displayName') ?? '';
      _nameCtrl.text = _name;
      _serverId = prefs.getString('serverId') ?? kCallServers.first.id;
      _recents = decodeRecents(prefs.getString('recents'));
      _loaded = true;
    });
    // Silent update check; only speaks up when a newer release exists.
    _checkUpdate(manual: false);
  }

  Future<void> _saveName(String v) async {
    _name = v.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('displayName', _name);
  }

  Future<void> _saveServer(String id) async {
    setState(() => _serverId = id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('serverId', id);
  }

  Future<void> _recordRecent(RecentCall entry) async {
    final next = addRecent(_recents, entry);
    setState(() => _recents = next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('recents', encodeRecents(next));
  }

  Future<void> _clearRecents() async {
    setState(() => _recents = const []);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('recents');
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _share(String text) async {
    try {
      await _native.invokeMethod('shareText', {'text': text});
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      _snack('শেয়ার খোলা যায়নি, লিংক কপি করা হয়েছে');
    }
  }

  Future<void> _startCall({
    required String host,
    required String room,
    required bool audioOnly,
    required String direction,
  }) async {
    await _saveName(_nameCtrl.text);
    await _recordRecent(RecentCall(
      host: host,
      room: room,
      audioOnly: audioOnly,
      direction: direction,
      atMillis: DateTime.now().millisecondsSinceEpoch,
    ));
    final url = buildCallUrl(
      host: host,
      room: room,
      displayName: _name,
      audioOnly: audioOnly,
    );
    try {
      await _native.invokeMethod('startCall', {
        'url': url,
        'host': host,
        'audioOnly': audioOnly,
        'inviteText':
            inviteShareText(host: host, room: room, audioOnly: audioOnly),
      });
    } catch (e) {
      _snack('কল খোলা যায়নি: $e');
    }
  }

  Future<void> _createCall(bool audioOnly) async {
    final hex = generateRoomHex();
    final room = roomNameForHex(hex);
    final host = _server.host;
    final link = inviteLink(host, room);
    final code = displayCodeForHex(hex);
    // Record the room as soon as it is created, so closing this dialog
    // never loses it — it stays reachable from Recent calls.
    await _recordRecent(RecentCall(
      host: host,
      room: room,
      audioOnly: audioOnly,
      direction: 'created',
      atMillis: DateTime.now().millisecondsSinceEpoch,
    ));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(audioOnly ? 'অডিও কল তৈরি' : 'ভিডিও কল তৈরি'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                  'এই লিংক বা কোড যাকে পাঠাবেন, সে কলে যোগ দিতে পারবে। লিংকটা শুধু বিশ্বস্ত মানুষকে দিন — লিংক যার কাছে থাকবে, সে-ই ঢুকতে পারবে।'),
              const SizedBox(height: 12),
              const Text('কোড', style: TextStyle(fontWeight: FontWeight.bold)),
              SelectableText(code),
              const SizedBox(height: 8),
              const Text('লিংক', style: TextStyle(fontWeight: FontWeight.bold)),
              SelectableText(link),
              const SizedBox(height: 8),
              const Text(
                  'অন্য জন লিংকটা ব্রাউজারে খুললেই বা SS Call-এ কোড বসালেই যোগ দিতে পারবে। অ্যাপ বন্ধ থাকলে কল বাজবে না — তাকে লিংক খুলতে হবে।'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('বাতিল'),
          ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              _snack('লিংক কপি হয়েছে');
            },
            child: const Text('লিংক কপি'),
          ),
          TextButton(
            onPressed: () => _share(inviteShareText(
                host: host, room: room, audioOnly: audioOnly)),
            child: const Text('শেয়ার করুন'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _startCall(
                  host: host,
                  room: room,
                  audioOnly: audioOnly,
                  direction: 'created');
            },
            child: const Text('এখন কলে ঢুকুন'),
          ),
        ],
      ),
    );
  }

  Future<void> _joinCall(bool audioOnly) async {
    final parsed = parseInvite(_joinCtrl.text, defaultHost: _server.host);
    if (parsed == null) {
      _snack(
          'কোড বা লিংক ঠিক নয়। SS Call-এর পুরো লিংক বা পুরো কোডটা বসান।');
      return;
    }
    if (!parsed.hostFromLink) {
      // A bare code carries no server. Joining uses the server selected
      // here; if the creator used a different one, this would silently
      // land in an empty room — name the server and confirm first.
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('কোন সার্ভারে যোগ দেবেন?'),
          content: Text(
              'শুধু কোড দিলে কলটা আপনার বেছে নেওয়া সার্ভারে খুলবে: ${_server.label}।\n\n'
              'যিনি কল তৈরি করেছেন তিনি অন্য সার্ভার ব্যবহার করে থাকলে আপনারা আলাদা রুমে পড়বেন — সেক্ষেত্রে কোডের বদলে পুরো লিংকটা বসান।'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('বাতিল')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('এই সার্ভারেই যোগ দিন')),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }
    _startCall(
        host: parsed.host,
        room: parsed.room,
        audioOnly: audioOnly,
        direction: 'joined');
  }

  // ---------- update ----------
  // Sajib's popup rule: পরে = automatic popup again after 3 days,
  // cross (✕) = again after 7 days, persisted across restarts for the
  // snoozed version only. Manual check always shows immediately.
  static const _kSnoozeUntilKey = 'updateSnoozeUntilMillis';
  static const _kSnoozedVersionKey = 'updateSnoozedVersion';

  Future<void> _checkUpdate({required bool manual}) async {
    try {
      final info = await fetchLatestRelease();
      if (!mounted) return;
      if (!isNewerVersion(info.version, kAppVersion)) {
        if (manual) _snack('আপনি সর্বশেষ সংস্করণেই আছেন (v$kAppVersion)');
        return;
      }
      if (!manual) {
        final prefs = await SharedPreferences.getInstance();
        final untilMillis = prefs.getInt(_kSnoozeUntilKey);
        final show = shouldShowUpdatePopup(
          manual: false,
          now: DateTime.now(),
          snoozeUntil: untilMillis == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(untilMillis),
          snoozedVersion: prefs.getString(_kSnoozedVersionKey),
          latestVersion: info.version,
        );
        if (!show || !mounted) return;
      }
      final abis = await _native
              .invokeListMethod<String>('supportedAbis')
              .catchError((_) => <String>['arm64-v8a']) ??
          <String>['arm64-v8a'];
      final asset = pickApkAsset(info.assets,
          version: info.version, supportedAbis: abis);
      if (!mounted) return;
      if (asset == null) {
        if (manual) {
          _snack(
              'নতুন সংস্করণ v${info.version} আছে, কিন্তু এই ফোনের জন্য আপডেট ফাইল পাওয়া যায়নি');
        }
        return;
      }
      // Explicit choice required: tapping outside or pressing back
      // does not dismiss, so it can never silently count as পরে/cross.
      final choice = await showDialog<UpdatePopupChoice>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text('নতুন সংস্করণ v${info.version}')),
                IconButton(
                  tooltip: 'বন্ধ করুন',
                  icon: const Icon(Icons.close),
                  onPressed: () =>
                      Navigator.pop(ctx, UpdatePopupChoice.close),
                ),
              ],
            ),
            content: Text(info.notes.isEmpty
                ? 'SS Call-এর নতুন সংস্করণ এসেছে। এখন আপডেট করবেন?'
                : info.notes),
            actions: [
              TextButton(
                  onPressed: () =>
                      Navigator.pop(ctx, UpdatePopupChoice.later),
                  child: const Text('পরে')),
              FilledButton(
                  onPressed: () =>
                      Navigator.pop(ctx, UpdatePopupChoice.update),
                  child: const Text('আপডেট করুন')),
            ],
          ),
        ),
      );
      if (choice == null || !mounted) return;
      final prefs = await SharedPreferences.getInstance();
      final snoozeUntil = updateSnoozeUntil(DateTime.now(), choice);
      if (snoozeUntil != null) {
        await prefs.setInt(
            _kSnoozeUntilKey, snoozeUntil.millisecondsSinceEpoch);
        await prefs.setString(_kSnoozedVersionKey, info.version);
        return;
      }
      // Updating: clear any snooze so a failed download/install does
      // not hide the popup on the next launch.
      await prefs.remove(_kSnoozeUntilKey);
      await prefs.remove(_kSnoozedVersionKey);
      if (mounted) await _downloadAndInstall(asset);
    } catch (e) {
      // Exact error on manual check — never claim "latest version"
      // when the check itself failed. Automatic check stays silent.
      if (manual) _snack('আপডেট যাচাই করা যায়নি: $e');
    }
  }

  Future<void> _downloadAndInstall(UpdateAsset asset) async {
    final canInstall =
        await _native.invokeMethod<bool>('canInstallPackages') ?? false;
    if (!canInstall) {
      _snack('আপডেট বসাতে SS Call-কে "অজানা অ্যাপ বসানোর" অনুমতি দিন, তারপর আবার চেষ্টা করুন।');
      await _native.invokeMethod('requestInstallPermission');
      return;
    }
    // Application support dir = app files dir, covered by the
    // files-path FileProvider root (NOT app_flutter/documents).
    final dir = await getApplicationSupportDirectory();
    final dest = updateApkDestPath(dir.path, asset.name);
    var progress = 0.0;
    if (!mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          // Progress is pushed through a microtask-friendly rebuild.
          Future.delayed(const Duration(milliseconds: 300), () {
            if (ctx.mounted) setLocal(() {});
          });
          return AlertDialog(
            title: const Text('আপডেট ডাউনলোড হচ্ছে'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              LinearProgressIndicator(
                  value: progress > 0 ? progress : null),
              const SizedBox(height: 8),
              Text(progress > 0
                  ? '${(progress * 100).toStringAsFixed(0)}%'
                  : 'অপেক্ষা করুন…'),
            ]),
          );
        },
      ),
    );
    try {
      await downloadUpdateApk(asset, dest, onProgress: (p) => progress = p);
      if (mounted) Navigator.pop(context);
      await _native.invokeMethod('installApk', {'path': dest});
    } catch (e) {
      if (mounted) Navigator.pop(context);
      _snack('আপডেট ডাউনলোড ব্যর্থ: $e');
    }
  }

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final pages = [_homePage(), _recentPage(), _settingsPage()];
    return Scaffold(
      appBar: AppBar(
        title: const Text('SS Call'),
        actions: [
          IconButton(
            tooltip: 'আপডেট যাচাই',
            icon: const Icon(Icons.system_update_alt),
            onPressed: () => _checkUpdate(manual: true),
          ),
        ],
      ),
      body: pages[_tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.call), label: 'কল'),
          NavigationDestination(icon: Icon(Icons.history), label: 'সাম্প্রতিক'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'সেটিংস'),
        ],
      ),
    );
  }

  Widget _homePage() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [kBlue, kTeal, kGreen]),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.video_call, color: Colors.white, size: 44),
              SizedBox(height: 8),
              Text('ফ্রি ভিডিও ও অডিও কল',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold)),
              SizedBox(height: 4),
              Text('Coin নেই, login নেই। লিংক বা কোড দিয়ে পরিচিতদের সঙ্গে কল করুন।',
                  style: TextStyle(color: Colors.white)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _nameCtrl,
          decoration: const InputDecoration(
            labelText: 'আপনার নাম (কলে দেখাবে)',
            prefixIcon: Icon(Icons.person),
          ),
          onChanged: _saveName,
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _createCall(false),
              icon: const Icon(Icons.videocam),
              label: const Text('ভিডিও কল শুরু'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton.tonalIcon(
              onPressed: () => _createCall(true),
              icon: const Icon(Icons.call),
              label: const Text('অডিও কল শুরু'),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Text('সার্ভার: ${_server.label}',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('কলে যোগ দিন',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TextField(
                  controller: _joinCtrl,
                  decoration: const InputDecoration(
                    labelText: 'কোড বা পুরো লিংক বসান',
                    prefixIcon: Icon(Icons.link),
                  ),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _joinCall(false),
                      icon: const Icon(Icons.video_call),
                      label: const Text('ভিডিওতে যোগ দিন'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _joinCall(true),
                      icon: const Icon(Icons.phone_in_talk),
                      label: const Text('অডিওতে যোগ দিন'),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          color: Theme.of(context).colorScheme.errorContainer,
          child: const Padding(
            padding: EdgeInsets.all(16),
            child: Row(children: [
              Icon(Icons.lock),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                    'সাবধান: লিংক বা কোড যার কাছে থাকবে, সে-ই কলে ঢুকতে পারবে। শুধু বিশ্বস্ত মানুষকে পাঠান।'),
              ),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _recentPage() {
    if (_recents.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
              'এখনো কোনো কল হয়নি।\n"কল" ট্যাব থেকে ভিডিও বা অডিও কল শুরু করুন।',
              textAlign: TextAlign.center),
        ),
      );
    }
    return Column(children: [
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: _clearRecents,
          icon: const Icon(Icons.delete_sweep),
          label: const Text('সব মুছুন'),
        ),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: _recents.length,
          itemBuilder: (ctx, i) {
            final r = _recents[i];
            final when = DateTime.fromMillisecondsSinceEpoch(r.atMillis);
            return ListTile(
              leading: CircleAvatar(
                child: Icon(r.audioOnly ? Icons.call : Icons.videocam),
              ),
              title: Text(r.direction == 'created'
                  ? 'আপনি শুরু করেছিলেন'
                  : 'আপনি যোগ দিয়েছিলেন'),
              subtitle: Text(
                  '${r.host}\n${when.day}/${when.month}/${when.year} ${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}'),
              isThreeLine: true,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'লিংক শেয়ার',
                  icon: const Icon(Icons.share),
                  onPressed: () => _share(inviteShareText(
                      host: r.host, room: r.room, audioOnly: r.audioOnly)),
                ),
                IconButton(
                  tooltip: 'আবার কল',
                  icon: const Icon(Icons.video_call),
                  onPressed: () => _startCall(
                      host: r.host,
                      room: r.room,
                      audioOnly: false,
                      direction: 'joined'),
                ),
              ]),
              onTap: () => _startCall(
                  host: r.host,
                  room: r.room,
                  audioOnly: r.audioOnly,
                  direction: 'joined'),
            );
          },
        ),
      ),
    ]);
  }

  Widget _settingsPage() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('কল সার্ভার',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text(
            'একটা সার্ভার না চললে আরেকটা বেছে নিন। দুই পক্ষকে একই লিংকেই থাকতে হবে।'),
        const SizedBox(height: 8),
        for (final s in kCallServers)
          RadioListTile<String>(
            value: s.id,
            groupValue: _serverId,
            onChanged: (v) {
              if (v != null) _saveServer(v);
            },
            title: Text(s.label),
            subtitle: Text(s.noteBn),
          ),
        const Divider(height: 32),
        ListTile(
          leading: const Icon(Icons.system_update_alt),
          title: const Text('আপডেট যাচাই করুন'),
          subtitle: const Text('সংস্করণ v$kAppVersion'),
          onTap: () => _checkUpdate(manual: true),
        ),
        const Divider(height: 32),
        const Text('জেনে রাখুন',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text(
          '• কল করতে ইন্টারনেট লাগবে।\n'
          '• অন্য জনকে লিংকটা খুলতে বা SS Call-এ কোড বসাতে হবে। অ্যাপ বন্ধ থাকলে ফোনে কল বাজবে না — imo/WhatsApp-এর মতো incoming ring এতে নেই।\n'
          '• ফোন নম্বর দিয়ে login নেই, contacts-ও sync হয় না।\n'
          '• কল চলে তৃতীয় পক্ষের ফ্রি সার্ভারের মাধ্যমে (Fairmeeting/Greenhost/Jitsi)। সার্ভার বদলাতে বা বন্ধ হতে পারে; তখন সেটিংস থেকে অন্য সার্ভার বেছে নিন।\n'
          '• Fairmeeting-এ fair-use হিসেবে এক কলে প্রায় ১ ঘণ্টা পর্যন্ত ফ্রি; বেশি সময় বা নিয়মিত ব্যবহারে তাদের pro plan লাগতে পারে।\n'
          '• লিংক বা কোড শুধু বিশ্বস্ত মানুষকে দিন — যার কাছে লিংক থাকবে, সে-ই কলে ঢুকতে পারবে।\n'
          '• কলের ভিতরে mute, camera বন্ধ/চালু, chat আর hang up বাটন পাবেন।',
        ),
      ],
    );
  }
}
