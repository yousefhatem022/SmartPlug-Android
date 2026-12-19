import 'dart:async';
import 'dart:convert';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const apiBase = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:8000',
);
const navy = Color(0xff0b1220);
const panel = Color(0xff142137);
const accent = Color(0xff78aaff);

void main() => runApp(const SmartPlugApp());

class SmartPlugApp extends StatelessWidget {
  const SmartPlugApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'SmartPlug IoT',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: navy,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff397ce7),
          brightness: Brightness.dark,
          surface: panel,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xff0e192a),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xff30415c)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xff30415c)),
          ),
        ),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final usernameController = TextEditingController(text: 'admin');
  final passwordController = TextEditingController();
  String? token;
  Map<String, dynamic>? device;
  List<dynamic> telemetry = [];
  List<dynamic> events = [];
  List<dynamic> commands = [];
  String error = '';
  String info = '';
  Timer? timer;
  bool busy = false;
  bool refreshing = false;
  double currentLimit = 8;
  double temperatureLimit = 60;
  bool currentLimitEnabled = true;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final prefs = await SharedPreferences.getInstance();
    token = prefs.getString('smartplug_token');
    if (token != null) {
      await refresh();
      if (token != null) _startPolling();
    }
    if (mounted) setState(() {});
  }

  void _startPolling() {
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 3), (_) => refresh());
  }

  Future<dynamic> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$apiBase$path');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
    late http.Response response;
    if (method == 'POST') {
      response = await http.post(uri, headers: headers, body: jsonEncode(body ?? {}));
    } else {
      response = await http.get(uri, headers: headers);
    }
    dynamic decoded;
    try {
      decoded = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    } catch (_) {
      decoded = <String, dynamic>{};
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 401) await _logout();
      final detail = decoded is Map ? decoded['detail'] : null;
      throw Exception(detail ?? 'Request failed (${response.statusCode})');
    }
    return decoded;
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    setState(() { busy = true; error = ''; });
    try {
      final response = await http.post(
        Uri.parse('$apiBase/api/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'username': usernameController.text.trim(),
          'password': passwordController.text,
        }),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode != 200) {
        throw Exception(data is Map ? data['detail'] ?? 'Login failed' : 'Login failed');
      }
      token = data['accessToken'] as String;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('smartplug_token', token!);
      passwordController.clear();
      await refresh();
      _startPolling();
    } catch (e) {
      if (mounted) setState(() => error = _cleanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    if (token == null || refreshing) return;
    refreshing = true;
    try {
      final results = await Future.wait([
        _request('/api/device'),
        _request('/api/telemetry?limit=80'),
        _request('/api/events?limit=12'),
        _request('/api/commands?limit=10'),
      ]);
      if (!mounted) return;
      setState(() {
        device = Map<String, dynamic>.from(results[0] as Map);
        telemetry = List<dynamic>.from(results[1] as List);
        events = List<dynamic>.from(results[2] as List);
        commands = List<dynamic>.from(results[3] as List);
        error = '';
      });
    } catch (e) {
      if (mounted && token != null) setState(() => error = _cleanError(e));
    } finally {
      refreshing = false;
    }
  }

  Future<void> _sendCommand(String path, [Map<String, dynamic>? body, String label = 'Command']) async {
    setState(() { busy = true; info = ''; });
    try {
      await _request(path, method: 'POST', body: body ?? {});
      if (mounted) {
        setState(() => info = '$label queued. Waiting for ESP32 acknowledgement; this does not yet confirm physical execution.');
      }
      await refresh();
    } catch (e) {
      if (mounted) setState(() => error = _cleanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _logout() async {
    timer?.cancel();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('smartplug_token');
    if (!mounted) return;
    setState(() {
      token = null;
      device = null;
      telemetry = [];
      events = [];
      commands = [];
      info = '';
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    usernameController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (token == null) return _loginScreen();

    final latest = (device?['lastTelemetry'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final online = device?['online'] == true;
    final relayOn = device?['relayOn'] == true;
    final fault = (device?['faultCode'] as num?)?.toInt() ?? 0;
    final pending = commands.where((item) {
      final state = (item as Map)['state'];
      return state == 'queued' || state == 'published';
    }).length;

    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [Icon(Icons.bolt, color: accent), SizedBox(width: 8), Text('SmartPlug IoT')]),
        actions: [
          IconButton(onPressed: refresh, icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
          IconButton(onPressed: _logout, icon: const Icon(Icons.logout), tooltip: 'Sign out'),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            _deviceHeader(online),
            if (error.isNotEmpty) _message(error, isError: true),
            if (info.isNotEmpty) _message(info),
            const SizedBox(height: 14),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: MediaQuery.sizeOf(context).width > 600 ? 4 : 2,
              childAspectRatio: 1.55,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              children: [
                _metric('Voltage', '${_number(latest['voltageV'], 1)} V', Icons.bolt),
                _metric('Current', '${_number(latest['currentA'], 2)} A', Icons.electric_bolt),
                _metric('Apparent power', '${_number(latest['apparentPowerVA'], 0)} VA', Icons.power),
                _metric('Temperature', '${_number(latest['temperatureC'], 1)} °C', Icons.thermostat),
              ],
            ),
            const SizedBox(height: 14),
            _chartCard(),
            const SizedBox(height: 14),
            _relayCard(online, relayOn, fault),
            const SizedBox(height: 14),
            _protectionCard(online),
            const SizedBox(height: 14),
            _safetyCard(online, fault, latest),
            const SizedBox(height: 14),
            _eventsCard(),
            const SizedBox(height: 14),
            _commandsCard(pending),
            const SizedBox(height: 20),
            const Center(child: Text('SmartPlug IoT · Apparent power and energy are shown as VA / VAh', style: TextStyle(color: Colors.white38, fontSize: 11))),
          ],
        ),
      ),
    );
  }

  Widget _loginScreen() => Scaffold(
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.bolt, size: 52, color: accent),
              const SizedBox(height: 10),
              const Text('SmartPlug IoT', textAlign: TextAlign.center, style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text('Sign in to your private device dashboard', textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)),
              const SizedBox(height: 28),
              TextField(controller: usernameController, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person_outline))),
              const SizedBox(height: 12),
              TextField(controller: passwordController, obscureText: true, onSubmitted: (_) => _login(), decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline))),
              const SizedBox(height: 18),
              FilledButton(onPressed: busy ? null : _login, child: Padding(padding: const EdgeInsets.all(12), child: Text(busy ? 'Signing in…' : 'Sign in'))),
              if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error, style: const TextStyle(color: Colors.redAccent))),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _deviceHeader(bool online) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(children: [
        Icon(Icons.circle, size: 11, color: online ? Colors.greenAccent : Colors.redAccent),
        const SizedBox(width: 9),
        Text(online ? 'Device online' : 'Device offline', style: const TextStyle(fontWeight: FontWeight.w600)),
        const Spacer(),
        Flexible(child: Text(device?['deviceId']?.toString() ?? 'smartplug-01', overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 12))),
      ]),
    ),
  );

  Widget _metric(String label, String value, IconData icon) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Icon(icon, color: accent, size: 21),
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
      ]),
    ),
  );

  Widget _chartCard() {
    final spots = <FlSpot>[];
    for (var i = 0; i < telemetry.length; i++) {
      final row = telemetry[i] as Map;
      final value = row['apparentPowerVA'];
      if (value is num) spots.add(FlSpot(i.toDouble(), value.toDouble()));
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Power history', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 3),
          const Text('Apparent power · recent samples', style: TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 18),
          SizedBox(
            height: 190,
            child: spots.length < 2
                ? const Center(child: Text('Waiting for telemetry samples…', style: TextStyle(color: Colors.white54)))
                : LineChart(LineChartData(
                    minX: spots.first.x,
                    maxX: spots.last.x,
                    gridData: FlGridData(show: true, drawVerticalLine: false, getDrawingHorizontalLine: (_) => const FlLine(color: Color(0xff293a56), strokeWidth: .7)),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      bottomTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 38, getTitlesWidget: (value, meta) => Text(value.toStringAsFixed(0), style: const TextStyle(color: Colors.white38, fontSize: 10)))),
                    ),
                    lineBarsData: [LineChartBarData(
                      spots: spots,
                      isCurved: true,
                      color: accent,
                      barWidth: 2.5,
                      dotData: const FlDotData(show: false),
                      belowBarData: BarAreaData(show: true, color: accent.withOpacity(.12)),
                    )],
                  )),
          ),
        ]),
      ),
    );
  }

  Widget _relayCard(bool online, bool relayOn, int fault) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(children: [
        const Text('SMART RELAY', style: TextStyle(color: Colors.white54, letterSpacing: 2, fontSize: 11)),
        const SizedBox(height: 12),
        Icon(Icons.power_settings_new, size: 58, color: relayOn ? Colors.greenAccent : Colors.white54),
        Text(relayOn ? 'ON' : 'OFF', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        Text(relayOn ? 'Load is enabled' : 'Load is disconnected', style: const TextStyle(color: Colors.white54, fontSize: 12)),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: FilledButton(
          onPressed: busy || !online || fault != 0 ? null : () => _sendCommand('/api/commands/relay', {'on': !relayOn}, 'Relay command'),
          child: Text(relayOn ? 'Turn off' : 'Turn on'),
        )),
        if (fault != 0) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Protection fault: relay control is locked', style: TextStyle(color: Colors.redAccent, fontSize: 12))),
      ]),
    ),
  );

  Widget _protectionCard(bool online) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Protection settings', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        Row(children: [const Text('Current limit'), const Spacer(), Text('${currentLimit.toStringAsFixed(1)} A', style: const TextStyle(color: accent))]),
        Slider(value: currentLimit, min: .2, max: 10, divisions: 98, onChanged: (v) => setState(() => currentLimit = v)),
        Row(children: [const Text('Temperature limit'), const Spacer(), Text('${temperatureLimit.toStringAsFixed(0)} °C', style: const TextStyle(color: accent))]),
        Slider(value: temperatureLimit, min: 25, max: 90, divisions: 65, onChanged: (v) => setState(() => temperatureLimit = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Enable current limit', style: TextStyle(fontSize: 13)), value: currentLimitEnabled, onChanged: (v) => setState(() => currentLimitEnabled = v)),
        SizedBox(width: double.infinity, child: FilledButton.tonal(
          onPressed: busy || !online ? null : () => _sendCommand('/api/commands/limits', {
            'currentLimitA': currentLimit,
            'temperatureLimitC': temperatureLimit,
            'currentLimitEnabled': currentLimitEnabled,
          }, 'Protection settings'),
          child: const Text('Save protection limits'),
        )),
      ]),
    ),
  );

  Widget _safetyCard(bool online, int fault, Map<String, dynamic> latest) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Safety & energy', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        _infoRow('Protection status', fault == 0 ? 'SAFE' : 'FAULT $fault', valueColor: fault == 0 ? Colors.greenAccent : Colors.redAccent),
        _infoRow('Load detected', latest['loadConnected'] == true ? 'YES' : latest['loadConnected'] == false ? 'NO' : '—'),
        _infoRow('Apparent energy', '${_number(latest['apparentEnergyVAh'], 2)} VAh'),
        const SizedBox(height: 8),
        SizedBox(width: double.infinity, child: FilledButton.tonal(
          onPressed: busy || !online || fault == 0 ? null : () => _sendCommand('/api/commands/reset-fault', {}, 'Fault reset'),
          child: const Text('Request safe fault reset'),
        )),
        const SizedBox(height: 8),
        SizedBox(width: double.infinity, child: OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent),
          onPressed: busy || !online ? null : () => _confirmEmergencyStop(),
          child: const Text('Emergency stop'),
        )),
        const Padding(padding: EdgeInsets.only(top: 10), child: Text('Energy is apparent energy (VAh), not billing-grade kWh.', style: TextStyle(color: Colors.white38, fontSize: 11))),
      ]),
    ),
  );

  Future<void> _confirmEmergencyStop() async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Emergency stop'),
      content: const Text('Send an emergency-stop command to the ESP32 now?'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Send stop'))],
    ));
    if (confirmed == true) await _sendCommand('/api/commands/emergency-stop', {}, 'Emergency stop');
  }

  Widget _eventsCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Recent events', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const Text('Device and protection activity', style: TextStyle(color: Colors.white54, fontSize: 12)),
        const SizedBox(height: 8),
        if (events.isEmpty) const _EmptyRow(text: 'No device events recorded yet.'),
        ...events.map((raw) {
          final item = raw as Map;
          final severity = item['severity']?.toString() ?? 'info';
          return _activityRow(
            item['message']?.toString() ?? 'Device event',
            '${item['type'] ?? 'event'} · ${_dateTime(item['timestamp'])}',
            severity,
          );
        }),
      ]),
    ),
  );

  Widget _commandsCard(int pending) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Command history', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        Text('${commands.length} recent · $pending awaiting acknowledgement', style: const TextStyle(color: Colors.white54, fontSize: 12)),
        const SizedBox(height: 8),
        if (commands.isEmpty) const _EmptyRow(text: 'No commands have been sent yet.'),
        ...commands.map((raw) {
          final item = raw as Map;
          final state = item['state']?.toString() ?? 'unknown';
          return _activityRow(
            _commandName(item['command']?.toString() ?? ''),
            '${_dateTime(item['createdAt'])}${item['responseMessage'] == null || item['responseMessage'] == '' ? '' : ' · ${item['responseMessage']}'}',
            state,
          );
        }),
      ]),
    ),
  );

  Widget _activityRow(String title, String subtitle, String state) {
    final color = switch (state.toLowerCase()) {
      'critical' || 'error' || 'rejected' || 'failed' || 'publish_failed' => Colors.redAccent,
      'warning' || 'queued' || 'published' => Colors.amberAccent,
      'acknowledged' || 'info' => Colors.greenAccent,
      _ => Colors.white54,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.circle, size: 8, color: color),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          Text(subtitle, style: const TextStyle(fontSize: 10, color: Colors.white54)),
        ])),
        const SizedBox(width: 8),
        Text(state.toUpperCase(), style: TextStyle(fontSize: 9, color: color, fontWeight: FontWeight.bold)),
      ]),
    );
  }

  Widget _infoRow(String title, String value, {Color valueColor = Colors.white}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(children: [Text(title, style: const TextStyle(color: Colors.white60, fontSize: 13)), const Spacer(), Text(value, style: TextStyle(color: valueColor, fontWeight: FontWeight.w600, fontSize: 13))]),
  );

  Widget _message(String text, {bool isError = false}) => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: isError ? const Color(0xff3b252d) : const Color(0xff18304a),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: isError ? const Color(0xff79404a) : const Color(0xff315a83)),
    ),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(isError ? Icons.warning_amber_rounded : Icons.schedule, size: 17, color: isError ? Colors.redAccent : accent),
      const SizedBox(width: 9),
      Expanded(child: Text(text, style: const TextStyle(fontSize: 11))),
    ]),
  );

  String _number(dynamic value, int decimals) => value is num ? value.toStringAsFixed(decimals) : '—';
  String _cleanError(Object e) => e.toString().replaceFirst('Exception: ', '');
  String _dateTime(dynamic value) {
    if (value == null) return 'Unknown time';
    final parsed = DateTime.tryParse(value.toString());
    return parsed == null ? value.toString() : '${parsed.toLocal()}'.split('.').first;
  }
  String _commandName(String value) => switch (value) {
    'set_relay' => 'Relay control',
    'set_limits' => 'Update protection limits',
    'reset_fault' => 'Reset protection fault',
    'emergency_stop' => 'Emergency stop',
    _ => value,
  };
}

class _EmptyRow extends StatelessWidget {
  const _EmptyRow({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Center(child: Text(text, style: const TextStyle(color: Colors.white54, fontSize: 12))),
  );
}
