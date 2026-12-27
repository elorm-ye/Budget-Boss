import '../models/category.dart';

class CategorizationService {
  CategorizationService._();
  static final CategorizationService instance = CategorizationService._();

  List<Category> _categories = [];

  void updateCategories(List<Category> categories) {
    _categories = categories;
  }

 
  (String, double) categorize(String merchant, double amount, {bool isCredit = false}) {
    if (isCredit) {
      final income = _categories.where((c) => c.name == 'Income').firstOrNull;
      if (income != null) return (income.id, 1.0);
    }
    final lower = merchant.toLowerCase();

    for (final cat in _categories) {
      for (final kw in cat.keywords) {
        if (kw.isNotEmpty && lower.contains(kw.toLowerCase())) {
          return (cat.id, 0.9);
        }
      }
    }

    if (amount <= 50 && (lower.contains('airtime') || lower.contains('data'))) {
      final airtimeCat = _categories.where((c) => c.name.contains('Airtime')).firstOrNull;
      if (airtimeCat != null) return (airtimeCat.id, 0.7);
    }

    final otherCat = _categories.where((c) => c.name == 'Other').firstOrNull;
    return (otherCat?.id ?? (_categories.isEmpty ? 'cat_12' : _categories.last.id), 0.1);
  }
}
