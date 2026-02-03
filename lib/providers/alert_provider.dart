import 'package:flutter/material.dart';
import '../models/alert_model.dart';

class AlertProvider extends ChangeNotifier {
  final List<AlertModel> _alerts = [];
  AlertModel? _lastAlert;

  List<AlertModel> get alerts => _alerts;
  AlertModel? get lastAlert => _lastAlert;

  void addAlert(AlertModel alert) {
    _alerts.insert(0, alert);
    _lastAlert = alert;
    notifyListeners();
  }

  void clearAlerts() {
    _alerts.clear();
    notifyListeners();
  }

  List<AlertModel> getAlertsOfType(String type) {
    return _alerts.where((alert) => alert.type == type).toList();
  }
}