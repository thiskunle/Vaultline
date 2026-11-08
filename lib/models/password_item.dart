import 'package:flutter/foundation.dart';

/// One saved login. Stored only inside the encrypted vault.
@immutable
class PasswordItem {
  const PasswordItem({
    required this.id,
    required this.title,
    this.username = '',
    required this.password,
    this.website = '',
    this.notes = '',
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String username;
  final String password;
  final String website;
  final String notes;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'username': username,
    'password': password,
    'website': website,
    'notes': notes,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory PasswordItem.fromJson(Map<String, dynamic> j) => PasswordItem(
    id: j['id'] as String,
    title: j['title'] as String,
    username: j['username'] as String? ?? '',
    password: j['password'] as String,
    website: j['website'] as String? ?? '',
    notes: j['notes'] as String? ?? '',
    updatedAt: DateTime.parse(j['updatedAt'] as String),
  );

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    return q.isEmpty ||
        title.toLowerCase().contains(q) ||
        username.toLowerCase().contains(q) ||
        website.toLowerCase().contains(q);
  }
}
