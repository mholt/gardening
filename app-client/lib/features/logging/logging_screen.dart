import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/activity_event.dart';
import '../../domain/area.dart';

class LoggingScreen extends ConsumerStatefulWidget {
  const LoggingScreen({super.key});

  @override
  ConsumerState<LoggingScreen> createState() => _LoggingScreenState();
}

class _LoggingScreenState extends ConsumerState<LoggingScreen> {
  final TextEditingController _eventTypeController =
      TextEditingController(text: 'till');
  final TextEditingController _payloadController =
      TextEditingController(text: '{"depthInches":6}');

  bool _isLoading = false;
  String? _error;
  List<Area> _areas = const [];
  List<ActivityEvent> _events = const [];

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  @override
  void dispose() {
    _eventTypeController.dispose();
    _payloadController.dispose();
    super.dispose();
  }

  String _randomId() => '${DateTime.now().microsecondsSinceEpoch}';

  Future<void> _loadInitial() async {
    await _loadAreas();
    await _loadEvents();
  }

  Future<void> _loadAreas() async {
    try {
      final areas = await ref.read(gardenRepositoryProvider).listAreas();
      setState(() {
        _areas = areas;
      });
      if (areas.isNotEmpty && ref.read(selectedAreaIdProvider) == null) {
        ref.read(selectedAreaIdProvider.notifier).state = areas.first.id;
      }
    } catch (e) {
      setState(() {
        _error = '$e';
      });
    }
  }

  Future<void> _loadEvents() async {
    final selected = ref.read(selectedAreaIdProvider);
    if (selected == null || selected.isEmpty) {
      setState(() {
        _events = const [];
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final events =
          await ref.read(gardenRepositoryProvider).listEvents(areaId: selected);
      setState(() {
        _events = events;
      });
    } catch (e) {
      setState(() {
        _error = '$e';
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _createEvent() async {
    final selected = ref.read(selectedAreaIdProvider);
    if (selected == null || selected.isEmpty) {
      setState(() {
        _error = 'Select an area first.';
      });
      return;
    }

    try {
      final payload = jsonDecode(_payloadController.text) as Map<String, dynamic>;
      setState(() {
        _isLoading = true;
        _error = null;
      });

      await ref.read(gardenRepositoryProvider).createEvent(
            ActivityEvent(
              id: _randomId(),
              areaId: selected,
              eventType: _eventTypeController.text.trim().isEmpty
                  ? 'note'
                  : _eventTypeController.text.trim(),
              payloadJson: jsonEncode(payload),
              occurredAt: DateTime.now().toUtc(),
            ),
          );
      await _loadEvents();
    } catch (e) {
      setState(() {
        _error = 'Create event failed: $e';
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(selectedAreaIdProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Area Logging')),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _areas.any((a) => a.id == selected) ? selected : null,
              decoration: const InputDecoration(
                labelText: 'Area',
                border: OutlineInputBorder(),
              ),
              items: _areas
                  .map((area) => DropdownMenuItem(
                        value: area.id,
                        child: Text('${area.name} (${area.id})'),
                      ))
                  .toList(),
              onChanged: (value) {
                ref.read(selectedAreaIdProvider.notifier).state = value;
                _loadEvents();
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _eventTypeController,
              decoration: const InputDecoration(
                labelText: 'Event Type',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _payloadController,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Payload JSON',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _isLoading ? null : _createEvent,
                    child: const Text('Create Event'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isLoading ? null : _loadEvents,
                    child: const Text('Refresh Events'),
                  ),
                ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            const SizedBox(height: 8),
            const Text('Events', style: TextStyle(fontWeight: FontWeight.bold)),
            Expanded(
              child: ListView.builder(
                itemCount: _events.length,
                itemBuilder: (context, index) {
                  final event = _events[index];
                  return ListTile(
                    title: Text(event.eventType),
                    subtitle: Text(event.payloadJson),
                    trailing: Text(event.occurredAt.toLocal().toString()),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
