class IntakeForm {
  final String? id;
  final String clientId;

  Map<String, dynamic>? meals;
  Map<String, dynamic>? cravings;
  Map<String, dynamic>? preferences;
  Map<String, dynamic>? cuisines;
  Map<String, dynamic>? digestion;
  Map<String, dynamic>? exclusions;
  Map<String, dynamic>? autoPlanSettings;
  Map<String, dynamic>? adminNotes;

  /// NEW: Ratings for specific ingredients, ingredient categories, and cuisines.
  /// Each map is ratingKey -> rating string
  /// (e.g. "egg" -> "avoid", "dessert" -> "loved").
  Map<String, dynamic>? ingredientRatings;
  Map<String, dynamic>? ingredientCategoryRatings;
  Map<String, dynamic>? cuisineRatings;

  DateTime? createdAt;
  DateTime? updatedAt;

  IntakeForm({
    this.id,
    required this.clientId,
    this.meals,
    this.cravings,
    this.preferences,
    this.cuisines,
    this.digestion,
    this.exclusions,
    this.autoPlanSettings,
    this.adminNotes,
    this.ingredientRatings,
    this.ingredientCategoryRatings,
    this.cuisineRatings,
    this.createdAt,
    this.updatedAt,
  });

  factory IntakeForm.fromJson(Map<String, dynamic> json) {
    return IntakeForm(
      id: json['id'] as String?,
      clientId: json['client_id'] ?? '',
      meals: json['meals'] as Map<String, dynamic>?,
      cravings: json['cravings'] as Map<String, dynamic>?,
      preferences: json['preferences'] as Map<String, dynamic>?,
      cuisines: json['cuisines'] as Map<String, dynamic>?,
      digestion: json['digestion'] as Map<String, dynamic>?,
      exclusions: json['exclusions'] as Map<String, dynamic>?,
      autoPlanSettings: json['auto_plan_settings'] as Map<String, dynamic>?,
      adminNotes: json['admin_notes'] as Map<String, dynamic>?,

      /// NEW ratings fields
      ingredientRatings: json['ingredient_ratings'] as Map<String, dynamic>?,
      ingredientCategoryRatings:
          json['ingredient_category_ratings'] as Map<String, dynamic>?,
      cuisineRatings: json['cuisine_ratings'] as Map<String, dynamic>?,

      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'])
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.parse(json['updated_at'])
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'client_id': clientId,
      'meals': meals,
      'cravings': cravings,
      'preferences': preferences,
      'cuisines': cuisines,
      'digestion': digestion,
      'exclusions': exclusions,
      'auto_plan_settings': autoPlanSettings,
      'admin_notes': adminNotes,

      /// NEW ratings fields
      'ingredient_ratings': ingredientRatings,
      'ingredient_category_ratings': ingredientCategoryRatings,
      'cuisine_ratings': cuisineRatings,

      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  IntakeForm copyWith({
    String? id,
    String? clientId,
    Map<String, dynamic>? meals,
    Map<String, dynamic>? cravings,
    Map<String, dynamic>? preferences,
    Map<String, dynamic>? cuisines,
    Map<String, dynamic>? digestion,
    Map<String, dynamic>? exclusions,
    Map<String, dynamic>? autoPlanSettings,
    Map<String, dynamic>? adminNotes,
    Map<String, dynamic>? ingredientRatings,
    Map<String, dynamic>? ingredientCategoryRatings,
    Map<String, dynamic>? cuisineRatings,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return IntakeForm(
      id: id ?? this.id,
      clientId: clientId ?? this.clientId,
      meals: meals ?? this.meals,
      cravings: cravings ?? this.cravings,
      preferences: preferences ?? this.preferences,
      cuisines: cuisines ?? this.cuisines,
      digestion: digestion ?? this.digestion,
      exclusions: exclusions ?? this.exclusions,
      autoPlanSettings: autoPlanSettings ?? this.autoPlanSettings,
      adminNotes: adminNotes ?? this.adminNotes,

      ingredientRatings: ingredientRatings ?? this.ingredientRatings,
      ingredientCategoryRatings:
          ingredientCategoryRatings ?? this.ingredientCategoryRatings,
      cuisineRatings: cuisineRatings ?? this.cuisineRatings,

      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
