import 'template_models.dart';

abstract interface class TemplateRepository {
  Future<List<TemplateDefinition>> listForEvent(String eventId);
  Future<void> saveForEvent(String eventId, TemplateDefinition template);
  Future<void> renameForEvent(String eventId, String templateId, String name);
  Future<void> deleteForEvent(String eventId, String templateId);
  Future<void> setActive(String eventId, String templateId);
  Future<String?> activeTemplateId(String eventId);
}
