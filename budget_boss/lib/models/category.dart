import 'package:flutter/material.dart';
import '../core/constants/category_constants.dart';

/// Category model for transaction classification
class Category {
  final String id;
  final String name;
  final String icon;
  final int color;
  final String? parentId;
  final bool isCustom;
  final List<String> keywords;

  Category({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    this.parentId,
    this.isCustom = false,
    this.keywords = const [],
  });

  Color get colorValue => Color(color);
  IconData get iconData => CategoryConstants.getIcon(icon);

  Category copyWith({
    String? id,
    String? name,
    String? icon,
    int? color,
    String? parentId,
    bool? isCustom,
    List<String>? keywords,
  }) {
    return Category(
      id: id ?? this.id,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      color: color ?? this.color,
      parentId: parentId ?? this.parentId,
      isCustom: isCustom ?? this.isCustom,
      keywords: keywords ?? this.keywords,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'icon': icon,
      'color': color,
      'parentId': parentId,
      'isCustom': isCustom ? 1 : 0,
      'keywords': keywords.join(','),
    };
  }

  factory Category.fromMap(Map<String, dynamic> map) {
    return Category(
      id: map['id'] as String,
      name: map['name'] as String,
      icon: map['icon'] as String,
      color: map['color'] as int,
      parentId: map['parentId'] as String?,
      isCustom: (map['isCustom'] as int?) == 1,
      keywords: (map['keywords'] as String?)?.isNotEmpty == true
          ? (map['keywords'] as String).split(',')
          : [],
    );
  }
}
