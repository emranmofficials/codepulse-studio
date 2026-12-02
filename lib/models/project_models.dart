/// Templates available when creating a new CodePulse project.
enum ProjectTemplate {
  blankWeb(
    id: 'blank_web',
    label: 'Blank Web',
    description: 'Clean HTML5, CSS3 & ES Module starter',
  ),
  landingPage(
    id: 'landing_page',
    label: 'Landing Page',
    description: 'Modern responsive hero, features & CTA page',
  ),
  dashboard(
    id: 'dashboard',
    label: 'Dashboard',
    description: 'Analytics cards, sidebar & interactive JS chart',
  ),
  empty(
    id: 'empty',
    label: 'Empty',
    description: 'Bare workspace ready for any code or stack',
  ),
  zipImport(
    id: 'zip_import',
    label: 'ZIP Import',
    description: 'Extract an existing ZIP archive into workspace',
  );

  const ProjectTemplate({
    required this.id,
    required this.label,
    required this.description,
  });

  final String id;
  final String label;
  final String description;
}

class Project {
  const Project({
    required this.id,
    required this.name,
    required this.rootPath,
    required this.templateId,
    required this.createdAt,
    required this.updatedAt,
    this.description = '',
    this.isExpanded = false,
  });

  final String id;
  final String name;
  final String rootPath;
  final String templateId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String description;
  final bool isExpanded;

  Project copyWith({
    String? name,
    String? rootPath,
    String? templateId,
    DateTime? updatedAt,
    String? description,
    bool? isExpanded,
  }) {
    return Project(
      id: id,
      name: name ?? this.name,
      rootPath: rootPath ?? this.rootPath,
      templateId: templateId ?? this.templateId,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      description: description ?? this.description,
      isExpanded: isExpanded ?? this.isExpanded,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'root_path': rootPath,
        'template_id': templateId,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'description': description,
      };

  factory Project.fromMap(Map<String, Object?> map) => Project(
        id: map['id'] as String,
        name: map['name'] as String,
        rootPath: map['root_path'] as String,
        templateId: (map['template_id'] as String?) ?? 'blank_web',
        createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
        description: (map['description'] as String?) ?? '',
      );
}

class ProjectFileEntry {
  const ProjectFileEntry({
    required this.relativePath,
    required this.name,
    required this.isDirectory,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final String relativePath;
  final String name;
  final bool isDirectory;
  final int sizeBytes;
  final DateTime modifiedAt;

  String get extension {
    final idx = name.lastIndexOf('.');
    if (idx == -1 || idx == name.length - 1) return '';
    return name.substring(idx + 1).toLowerCase();
  }
}

class FileBackup {
  const FileBackup({
    required this.id,
    required this.projectId,
    required this.relativePath,
    required this.previousContent,
    required this.newContent,
    required this.reason,
    required this.createdAt,
  });

  final String id;
  final String projectId;
  final String relativePath;
  final String previousContent;
  final String newContent;
  final String reason;
  final DateTime createdAt;

  Map<String, Object?> toMap() => {
        'id': id,
        'project_id': projectId,
        'relative_path': relativePath,
        'previous_content': previousContent,
        'new_content': newContent,
        'reason': reason,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory FileBackup.fromMap(Map<String, Object?> map) => FileBackup(
        id: map['id'] as String,
        projectId: map['project_id'] as String,
        relativePath: map['relative_path'] as String,
        previousContent: map['previous_content'] as String,
        newContent: map['new_content'] as String,
        reason: map['reason'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      );
}

class ClipboardFileRef {
  const ClipboardFileRef({
    required this.sourceProjectId,
    required this.sourceRootPath,
    required this.relativePath,
    required this.isDirectory,
  });

  final String sourceProjectId;
  final String sourceRootPath;
  final String relativePath;
  final bool isDirectory;
}
