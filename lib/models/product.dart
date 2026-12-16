import '../config.dart';

/// A product available in the community supermarket.
class Product {
  final String id;
  final String name;
  final String category;
  final double price;
  final String unit;
  final bool inStock;
  final String description;
  final String emoji;
  final String imageUrl;

  const Product({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    this.unit = '1 unit',
    this.inStock = true,
    required this.description,
    required this.emoji,
    this.imageUrl = '',
  });

  String get fullImageUrl {
    if (imageUrl.isEmpty) return '';
    if (imageUrl.startsWith('http')) return imageUrl;
    return '$apiBaseUrl$imageUrl';
  }

  factory Product.fromJson(Map<String, dynamic> json) {
    return Product(
      id: json['id'] as String,
      name: json['name'] as String,
      category: json['category'] as String,
      price: (json['price'] as num).toDouble(),
      unit: (json['unit'] as String?) ?? '1 unit',
      inStock: (json['inStock'] as bool?) ?? true,
      description: (json['description'] as String?) ?? '',
      emoji: (json['emoji'] as String?) ?? '🛒',
      imageUrl: (json['imageUrl'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'price': price,
        'unit': unit,
        'inStock': inStock,
        'description': description,
        'emoji': emoji,
        'imageUrl': imageUrl,
      };
}
