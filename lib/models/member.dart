/// A registered member among the 200 community households.
class Member {
  final String id;
  final String name;
  final String flatNo;
  final String block;
  final String address;
  final String phone;

  const Member({
    required this.id,
    required this.name,
    required this.flatNo,
    required this.block,
    required this.address,
    required this.phone,
  });

  factory Member.fromJson(Map<String, dynamic> json) {
    return Member(
      id: json['id'] as String,
      name: (json['name'] as String?) ?? 'Community Member',
      flatNo: (json['flatNo'] as String?) ?? '',
      block: (json['block'] as String?) ?? '',
      address: (json['address'] as String?) ?? '',
      phone: (json['phone'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'flatNo': flatNo,
        'block': block,
        'address': address,
        'phone': phone,
      };
}
