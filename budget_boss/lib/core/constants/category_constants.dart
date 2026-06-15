import 'package:flutter/material.dart';

/// Default categories with icons and colors for auto-categorization
class CategoryConstants {
  CategoryConstants._();

  static const List<Map<String, dynamic>> defaultCategories = [
    {
      'name': 'Food & Groceries',
      'icon': 'restaurant',
      'color': 0xFFFF6B35,
      'keywords': ['shoprite', 'melcom', 'kfc', 'papaye', 'restaurant', 'food', 'chop bar', 'waakye', 'market'],
    },
    {
      'name': 'Transport',
      'icon': 'directions_car',
      'color': 0xFF4E89AE,
      'keywords': ['uber', 'bolt', 'yango', 'gprtu', 'metro mass', 'trotro', 'taxi', 'fuel', 'transport'],
    },
    {
      'name': 'Airtime & Data',
      'icon': 'phone_android',
      'color': 0xFF9B59B6,
      'keywords': ['airtime', 'bundle', 'data', 'credit', 'mtn', 'vodafone', 'airteltigo'],
    },
    {
      'name': 'Utilities',
      'icon': 'bolt',
      'color': 0xFFF39C12,
      'keywords': ['ecg', 'ghana water', 'electricity', 'water', 'dstv', 'gotv', 'internet', 'wifi'],
    },
    {
      'name': 'Shopping',
      'icon': 'shopping_bag',
      'color': 0xFFE74C3C,
      'keywords': ['shop', 'store', 'mall', 'market', 'buy', 'purchase', 'accra mall', 'west hills'],
    },
    {
      'name': 'Entertainment',
      'icon': 'movie',
      'color': 0xFF1ABC9C,
      'keywords': ['cinema', 'silverbird', 'movie', 'game', 'event', 'concert', 'show'],
    },
    {
      'name': 'Health',
      'icon': 'local_hospital',
      'color': 0xFF2ECC71,
      'keywords': ['hospital', 'pharmacy', 'clinic', 'doctor', 'medicine', 'health', 'nhis'],
    },
    {
      'name': 'Education',
      'icon': 'school',
      'color': 0xFF3498DB,
      'keywords': ['school', 'university', 'college', 'fees', 'tuition', 'book'],
    },
    {
      'name': 'Transfers',
      'icon': 'swap_horiz',
      'color': 0xFF95A5A6,
      'keywords': ['transfer', 'sent to', 'send money'],
    },
    {
      'name': 'Withdrawals',
      'icon': 'account_balance_wallet',
      'color': 0xFF34495E,
      'keywords': ['cash out', 'withdraw', 'agent', 'atm'],
    },
    {
      'name': 'Income',
      'icon': 'account_balance',
      'color': 0xFF27AE60,
      'keywords': ['salary', 'payment', 'received', 'deposit', 'income'],
    },
    {
      'name': 'Other',
      'icon': 'more_horiz',
      'color': 0xFF7F8C8D,
      'keywords': [],
    },
  ];

  /// Map icon string names to IconData
  static IconData getIcon(String iconName) {
    switch (iconName) {
      case 'restaurant':
        return Icons.restaurant;
      case 'directions_car':
        return Icons.directions_car;
      case 'phone_android':
        return Icons.phone_android;
      case 'bolt':
        return Icons.bolt;
      case 'shopping_bag':
        return Icons.shopping_bag;
      case 'movie':
        return Icons.movie;
      case 'local_hospital':
        return Icons.local_hospital;
      case 'school':
        return Icons.school;
      case 'swap_horiz':
        return Icons.swap_horiz;
      case 'account_balance_wallet':
        return Icons.account_balance_wallet;
      case 'account_balance':
        return Icons.account_balance;
      case 'more_horiz':
        return Icons.more_horiz;
      case 'savings':
        return Icons.savings;
      case 'card_giftcard':
        return Icons.card_giftcard;
      default:
        return Icons.circle;
    }
  }
}
