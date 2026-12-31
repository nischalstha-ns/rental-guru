class MaintenanceRequestModel {
  final String id;
  final String propertyId;
  final String tenantId;
  final String? assignedManagerId;
  final String title;
  final String description;
  final String priority;
  final String status;
  final String? photoPath;
  final DateTime createdAt;
  final DateTime updatedAt;
  const MaintenanceRequestModel(
      {required this.id,
      required this.propertyId,
      required this.tenantId,
      this.assignedManagerId,
      required this.title,
      required this.description,
      required this.priority,
      required this.status,
      this.photoPath,
      required this.createdAt,
      required this.updatedAt});
  factory MaintenanceRequestModel.fromJson(Map<String, dynamic> j) =>
      MaintenanceRequestModel(
        id: j['id'] as String,
        propertyId: j['property_id'] as String,
        tenantId: j['tenant_id'] as String,
        assignedManagerId: j['assigned_manager_id'] as String?,
        title: j['title'] as String,
        description: j['description'] as String,
        priority: j['priority'] as String,
        status: j['status'] as String,
        photoPath: j['photo_path'] as String?,
        createdAt: DateTime.parse(j['created_at'] as String),
        updatedAt: DateTime.parse(j['updated_at'] as String),
      );
  Map<String, dynamic> toJson() => {
        'id': id,
        'property_id': propertyId,
        'tenant_id': tenantId,
        'assigned_manager_id': assignedManagerId,
        'title': title,
        'description': description,
        'priority': priority,
        'status': status,
        'photo_path': photoPath,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };
}
