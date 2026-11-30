/**
 * All UI text of the PMIMP components (rule 9: Custom Labels only), in one place.
 */
import boardTitle from "@salesforce/label/c.PMIMP_Board_Title";
import loading from "@salesforce/label/c.PMIMP_Board_Loading";
import readOnly from "@salesforce/label/c.PMIMP_Board_Read_Only";
import loadMore from "@salesforce/label/c.PMIMP_Board_Load_More";
import emptyColumn from "@salesforce/label/c.PMIMP_Board_Empty_Column";
import itemCount from "@salesforce/label/c.PMIMP_Board_Item_Count";
import errorTitle from "@salesforce/label/c.PMIMP_Board_Error_Title";
import retry from "@salesforce/label/c.PMIMP_Board_Retry";
import subtask from "@salesforce/label/c.PMIMP_Card_Subtask";
import unassigned from "@salesforce/label/c.PMIMP_Card_Unassigned";
import due from "@salesforce/label/c.PMIMP_Card_Due";
import parent from "@salesforce/label/c.PMIMP_Card_Parent";
import unexpectedError from "@salesforce/label/c.PMIMP_Error_Unexpected";
import moveFailed from "@salesforce/label/c.PMIMP_Board_Move_Failed";
import reopenTitle from "@salesforce/label/c.PMIMP_Board_Reopen_Title";
import moveMenu from "@salesforce/label/c.PMIMP_Card_Move_Menu";
import moveUp from "@salesforce/label/c.PMIMP_Card_Move_Up";
import moveDown from "@salesforce/label/c.PMIMP_Card_Move_Down";
import moveTo from "@salesforce/label/c.PMIMP_Card_Move_To";
import filterAssignee from "@salesforce/label/c.PMIMP_Filter_Assignee";
import filterAllAssignees from "@salesforce/label/c.PMIMP_Filter_All_Assignees";
import filterMine from "@salesforce/label/c.PMIMP_Filter_Mine";
import modalNewTitle from "@salesforce/label/c.PMIMP_Modal_New_Title";
import modalEditTitle from "@salesforce/label/c.PMIMP_Modal_Edit_Title";
import fieldTitle from "@salesforce/label/c.PMIMP_Field_Title";
import fieldDescription from "@salesforce/label/c.PMIMP_Field_Description";
import fieldStatus from "@salesforce/label/c.PMIMP_Field_Status";
import fieldPriority from "@salesforce/label/c.PMIMP_Field_Priority";
import fieldAssignee from "@salesforce/label/c.PMIMP_Field_Assignee";
import fieldDue from "@salesforce/label/c.PMIMP_Field_Due";
import fieldNone from "@salesforce/label/c.PMIMP_Field_None";
import modalSave from "@salesforce/label/c.PMIMP_Modal_Save";
import modalCancel from "@salesforce/label/c.PMIMP_Modal_Cancel";
import modalArchive from "@salesforce/label/c.PMIMP_Modal_Archive";
import modalSubtasks from "@salesforce/label/c.PMIMP_Modal_Subtasks";
import modalAddSubtask from "@salesforce/label/c.PMIMP_Modal_Add_Subtask";
import modalNewSubtask from "@salesforce/label/c.PMIMP_Modal_New_Subtask";
import modalArchiveTitle from "@salesforce/label/c.PMIMP_Modal_Archive_Title";
import modalArchiveConfirm from "@salesforce/label/c.PMIMP_Modal_Archive_Confirm";
import modalArchiveConfirmSubtasks from "@salesforce/label/c.PMIMP_Modal_Archive_Confirm_Subtasks";
import workflowTitle from "@salesforce/label/c.PMIMP_Workflow_Title";
import workflowEdit from "@salesforce/label/c.PMIMP_Workflow_Edit";
import workflowHide from "@salesforce/label/c.PMIMP_Workflow_Hide";
import workflowVersion from "@salesforce/label/c.PMIMP_Workflow_Version";
import workflowKey from "@salesforce/label/c.PMIMP_Workflow_Key";
import workflowLabel from "@salesforce/label/c.PMIMP_Workflow_Label";
import workflowCategory from "@salesforce/label/c.PMIMP_Workflow_Category";
import workflowColor from "@salesforce/label/c.PMIMP_Workflow_Color";
import workflowDefault from "@salesforce/label/c.PMIMP_Workflow_Default";
import workflowAddStatus from "@salesforce/label/c.PMIMP_Workflow_Add_Status";
import workflowRemove from "@salesforce/label/c.PMIMP_Workflow_Remove";
import workflowRestrict from "@salesforce/label/c.PMIMP_Workflow_Restrict";
import workflowTransitions from "@salesforce/label/c.PMIMP_Workflow_Transitions";
import workflowTemplate from "@salesforce/label/c.PMIMP_Workflow_Template";
import workflowApplyTemplate from "@salesforce/label/c.PMIMP_Workflow_Apply_Template";
import workflowSave from "@salesforce/label/c.PMIMP_Workflow_Save";
import workflowSaved from "@salesforce/label/c.PMIMP_Workflow_Saved";
import workflowMappingTitle from "@salesforce/label/c.PMIMP_Workflow_Mapping_Title";
import workflowMappingItem from "@salesforce/label/c.PMIMP_Workflow_Mapping_Item";
import workflowMappingSave from "@salesforce/label/c.PMIMP_Workflow_Mapping_Save";
import workflowReload from "@salesforce/label/c.PMIMP_Workflow_Reload";
import categoryNotStarted from "@salesforce/label/c.PMIMP_Category_Not_Started";
import categoryInProgress from "@salesforce/label/c.PMIMP_Category_In_Progress";
import categoryDone from "@salesforce/label/c.PMIMP_Category_Done";
import timelineTitle from "@salesforce/label/c.PMIMP_Timeline_Title";
import timelineEmpty from "@salesforce/label/c.PMIMP_Timeline_Empty";
import timelineShowMore from "@salesforce/label/c.PMIMP_Timeline_Show_More";
import timelineRefresh from "@salesforce/label/c.PMIMP_Timeline_Refresh";
import timelineSomeone from "@salesforce/label/c.PMIMP_Timeline_Someone";
import timelineEmptyValue from "@salesforce/label/c.PMIMP_Timeline_Empty_Value";
import activityCreated from "@salesforce/label/c.PMIMP_Activity_Created";
import activityUpdated from "@salesforce/label/c.PMIMP_Activity_Updated";
import activityStatusChanged from "@salesforce/label/c.PMIMP_Activity_Status_Changed";
import activityMoved from "@salesforce/label/c.PMIMP_Activity_Moved";
import activityAssigned from "@salesforce/label/c.PMIMP_Activity_Assigned";
import activityUnassigned from "@salesforce/label/c.PMIMP_Activity_Unassigned";
import activityArchived from "@salesforce/label/c.PMIMP_Activity_Archived";
import activityRestored from "@salesforce/label/c.PMIMP_Activity_Restored";

export const labels = {
  boardTitle,
  loading,
  readOnly,
  loadMore,
  emptyColumn,
  itemCount,
  errorTitle,
  retry,
  subtask,
  unassigned,
  due,
  parent,
  unexpectedError,
  moveFailed,
  reopenTitle,
  moveMenu,
  moveUp,
  moveDown,
  moveTo,
  filterAssignee,
  filterAllAssignees,
  filterMine,
  modalNewTitle,
  modalEditTitle,
  fieldTitle,
  fieldDescription,
  fieldStatus,
  fieldPriority,
  fieldAssignee,
  fieldDue,
  fieldNone,
  modalSave,
  modalCancel,
  modalArchive,
  modalSubtasks,
  modalAddSubtask,
  modalNewSubtask,
  modalArchiveTitle,
  modalArchiveConfirm,
  modalArchiveConfirmSubtasks,
  workflowTitle,
  workflowEdit,
  workflowHide,
  workflowVersion,
  workflowKey,
  workflowLabel,
  workflowCategory,
  workflowColor,
  workflowDefault,
  workflowAddStatus,
  workflowRemove,
  workflowRestrict,
  workflowTransitions,
  workflowTemplate,
  workflowApplyTemplate,
  workflowSave,
  workflowSaved,
  workflowMappingTitle,
  workflowMappingItem,
  workflowMappingSave,
  workflowReload,
  categoryNotStarted,
  categoryInProgress,
  categoryDone,
  timelineTitle,
  timelineEmpty,
  timelineShowMore,
  timelineRefresh,
  timelineSomeone,
  timelineEmptyValue,
  activityCreated,
  activityUpdated,
  activityStatusChanged,
  activityMoved,
  activityAssigned,
  activityUnassigned,
  activityArchived,
  activityRestored
};

/**
 * Fills {0}, {1}... placeholders.
 * @param {string} label label with placeholders
 * @param {...*} values values in placeholder order
 * @returns {string} the text
 */
export function format(label, ...values) {
  return String(label).replace(/\{(\d+)\}/g, (match, index) => {
    return values[index] === undefined ? match : String(values[index]);
  });
}
