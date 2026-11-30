/**
 * @description A workflow template for pickers (project creation, template switch).
 */
public with sharing class WorkflowTemplateDto {
  /** @description Template key (DeveloperName). */
  @AuraEnabled
  public String key;
  /** @description Display name. */
  @AuraEnabled
  public String label;
  /** @description Whether new projects use it by default. */
  @AuraEnabled
  public Boolean isDefault;

  /**
   * @description DTO of a template.
   * @param template record with DeveloperName, MasterLabel, Is_Default__c
   * @return the DTO
   */
  public static WorkflowTemplateDto fromRecord(
    Workflow_Template__mdt template
  ) {
    WorkflowTemplateDto dto = new WorkflowTemplateDto();
    dto.key = template.DeveloperName;
    dto.label = template.MasterLabel;
    dto.isDefault = template.Is_Default__c;
    return dto;
  }
}
