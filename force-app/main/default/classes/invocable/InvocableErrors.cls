/**
 * @description Turns a service error into the exception an invocable action throws, so a
 * Flow fault path gets the PMIMP error contract as text: "[CODE] message (request n)".
 * Unexpected errors are logged to Log__c first.
 */
public with sharing class InvocableErrors {
  /** @description Error of a PMIMP invocable action. */
  public class ActionException extends Exception {
  }

  /**
   * @description The exception to throw for an error.
   * @param source action name, for the technical log
   * @param e the error
   * @return the action exception
   */
  public static ActionException toActionException(String source, Exception e) {
    ErrorDto error = ErrorDto.fromException(e);
    if (error.code == ErrorCodes.INTERNAL_ERROR) {
      Logger.error(source, e).withCode(error.code);
      Logger.flush();
    }
    String text = '[' + error.code + '] ' + error.message;
    Object rowIndex = error.details?.get('rowIndex');
    if (rowIndex instanceof Integer) {
      text = String.format(
        System.Label.PMIMP_Error_Action_Row,
        new List<Object>{ text, ((Integer) rowIndex) + 1 }
      );
    }
    return new ActionException(text);
  }
}
