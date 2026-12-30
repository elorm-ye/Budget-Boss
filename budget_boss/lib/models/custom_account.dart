enum CustomAccountType { cash, bank, debt, business, other }

extension CustomAccountTypeLabel on CustomAccountType {
  String get label => switch (this) {
    CustomAccountType.cash => 'Cash',
    CustomAccountType.bank => 'Bank account',
    CustomAccountType.debt => 'Debt / liability',
    CustomAccountType.business => 'Business',
    CustomAccountType.other => 'Other account',
  };
}

/// Opening balance is the balance before the records assigned to this account.
/// Amounts are stored in pesewas. A liability can start with a negative amount.
class CustomAccount {
  final String id;
  final String name;
  final CustomAccountType type;
  final int openingPesewas;
  final bool archived;

  const CustomAccount({
    required this.id,
    required this.name,
    required this.type,
    required this.openingPesewas,
    this.archived = false,
  });

  double get openingBalance => openingPesewas / 100;

  CustomAccount copyWith({
    String? name, CustomAccountType? type, int? openingPesewas, bool? archived,
  }) => CustomAccount(
    id: id, name: name ?? this.name, type: type ?? this.type,
    openingPesewas: openingPesewas ?? this.openingPesewas,
    archived: archived ?? this.archived,
  );

  Map<String, dynamic> toMap() => {
    'id': id, 'name': name, 'type': type.index, 'openingPesewas': openingPesewas,
    'archived': archived ? 1 : 0,
  };

  factory CustomAccount.fromMap(Map<String, dynamic> map) => CustomAccount(
    id: map['id'] as String,
    name: map['name'] as String,
    type: CustomAccountType.values[map['type'] as int],
    openingPesewas: map['openingPesewas'] as int,
    archived: map['archived'] == 1,
  );
}
