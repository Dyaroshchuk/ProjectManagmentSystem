/**
 * @description Opaque keyset cursor for board columns: the position and ID of the last item
 * a page returned, base64url-encoded. Keyset (not offset) paging stays correct while other
 * cards move and has no 2,000-row OFFSET limit.
 */
public with sharing class BoardCursor {
  private static final String SEPARATOR = '|';

  /**
   * @description Cursor pointing after this item.
   * @param last last item of a page
   * @return cursor
   */
  public static String encode(Work_Item__c last) {
    String raw = String.valueOf(last.Position__c) + SEPARATOR + last.Id;
    return EncodingUtil.base64Encode(Blob.valueOf(raw))
      .replace('+', '-')
      .replace('/', '_');
  }

  /**
   * @description Restricts the criteria to items after the cursor; a blank cursor starts at
   * the top.
   * @param criteria criteria to restrict
   * @param cursor cursor from a previous page, or blank
   * @throws ValidationException for a cursor this class didn't produce
   */
  public static void applyTo(
    WorkItemSelector.Criteria criteria,
    String cursor
  ) {
    if (String.isBlank(cursor)) {
      return;
    }
    try {
      String raw = EncodingUtil.base64Decode(
          cursor.replace('-', '+').replace('_', '/')
        )
        .toString();
      List<String> parts = raw.split('\\|');
      criteria.afterPosition = Decimal.valueOf(parts[0]);
      criteria.afterId = Id.valueOf(parts[1]);
    } catch (Exception e) {
      throw (ValidationException) new ValidationException(
          Label.PMIMP_Error_Board_Cursor_Invalid
        )
        .withField('cursor');
    }
  }
}
