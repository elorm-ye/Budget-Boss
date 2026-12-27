import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Android subscription IDs identify SIM profiles, not slot indexes or carrier
/// names. Negative IDs and DEFAULT_SUBSCRIPTION_ID are not real subscriptions.
int? normalizeSmsSubscriptionId(Object? value) {
  final id = value is int ? value : int.tryParse(value?.toString() ?? '');
  return id != null && id >= 0 && id < 2147483647 ? id : null;
}

class SmsSimOption {
  final int id;
  final int slotIndex;
  final String carrier;

  const SmsSimOption({
    required this.id,
    required this.slotIndex,
    required this.carrier,
  });

  String get label {
    final slot = slotIndex >= 0 ? 'SIM ${slotIndex + 1}' : 'SIM profile $id';
    return carrier.isEmpty ? slot : '$slot • $carrier';
  }
}

/// The source controls only NEW SMS recording/import. Existing data is kept.
class SmsSourceSelection {
  final bool isAll;
  final int? subscriptionId;
  final String label;

  const SmsSourceSelection.all()
    : isAll = true,
      subscriptionId = null,
      label = 'All SIMs';
  const SmsSourceSelection.unavailable()
    : isAll = false,
      subscriptionId = null,
      label = 'Choose SIM again';
  const SmsSourceSelection._(this.subscriptionId, this.label) : isAll = false;

  factory SmsSourceSelection.forSim(SmsSimOption sim) {
    if (normalizeSmsSubscriptionId(sim.id) == null) {
      throw ArgumentError('SIM must have a valid Android subscription ID');
    }
    return SmsSourceSelection._(sim.id, sim.label);
  }

  factory SmsSourceSelection.fromStored(Object? raw) {
    if (raw == null || raw == 'all') return const SmsSourceSelection.all();
    try {
      final value = jsonDecode(raw as String);
      final id = normalizeSmsSubscriptionId(value['id']);
      final label = value['label'];
      if (id != null && label is String && label.isNotEmpty) {
        return SmsSourceSelection._(id, label);
      }
    } catch (_) {}
    return const SmsSourceSelection.unavailable();
  }

  bool get canSave => isAll || subscriptionId != null;

  bool accepts(int? incomingSubscriptionId) {
    if (isAll) return true;
    final id = normalizeSmsSubscriptionId(incomingSubscriptionId);
    return subscriptionId != null && subscriptionId == id;
  }

  String toStored() {
    if (isAll) return 'all';
    if (subscriptionId == null) throw StateError('Select a SIM first');
    return jsonEncode({'id': subscriptionId, 'label': label});
  }
}

class SmsSourceService {
  SmsSourceService._();
  static final instance = SmsSourceService._();
  static const preferenceKey = 'sms_source_selection';
  static const _channel = MethodChannel('budget_boss/sim');

  // Reload is important: the telephony background engine has a separate cache.
  Future<SmsSourceSelection> readSelection() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      return SmsSourceSelection.fromStored(prefs.get(preferenceKey));
    } catch (_) {
      // A failed/corrupt read must not silently widen a specific selection.
      return const SmsSourceSelection.unavailable();
    }
  }

  Future<void> saveSelection(SmsSourceSelection selection) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(preferenceKey, selection.toStored())) {
      throw StateError('Could not save SMS source');
    }
  }

  Future<bool> requestSimPermission() async {
    if (await Permission.phone.isGranted) return true;
    return (await Permission.phone.request()).isGranted;
  }

  Future<List<SmsSimOption>> activeSubscriptions() async {
    final raw =
        await _channel.invokeListMethod<dynamic>('getActiveSubscriptions') ??
        [];
    final result = <SmsSimOption>[];
    final seen = <int>{};
    for (final item in raw) {
      if (item is! Map) continue;
      final id = normalizeSmsSubscriptionId(item['id']);
      if (id == null || !seen.add(id)) continue;
      final slot = item['slotIndex'];
      result.add(
        SmsSimOption(
          id: id,
          slotIndex: slot is int ? slot : -1,
          carrier: item['carrier'] is String ? item['carrier'] as String : '',
        ),
      );
    }
    result.sort((a, b) {
      final slot = a.slotIndex.compareTo(b.slotIndex);
      return slot == 0 ? a.id.compareTo(b.id) : slot;
    });
    return result;
  }
}
