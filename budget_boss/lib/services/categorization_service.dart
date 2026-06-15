import '../models/category.dart';

/// Auto-categorization engine using keyword matching
class CategorizationService {
  CategorizationService._();
  static final CategorizationService instance = CategorizationService._();

  List<Category> _categories = [];

  void updateCategories(List<Category> categories) {
    _categories = categories;
  }

  /// Returns (categoryId, confidence) tuple
  (String, double) categorize(String merchant, double amount) {
    final lower = merchant.toLowerCase();

    for (final cat in _categories) {
      for (final kw in cat.keywords) {
        if (kw.isNotEmpty && lower.contains(kw.toLowerCase())) {
          return (cat.id, 0.9);
        }
      }
    }

    // Amount-based heuristics
    if (amount <= 50 && (lower.contains('airtime') || lower.contains('data'))) {
      final airtimeCat = _categories.where((c) => c.name.contains('Airtime')).firstOrNull;
      if (airtimeCat != null) return (airtimeCat.id, 0.7);
    }

    // Default to "Other"
    final otherCat = _categories.where((c) => c.name == 'Other').firstOrNull;
    return (otherCat?.id ?? _categories.last.id, 0.1);
  }
}
