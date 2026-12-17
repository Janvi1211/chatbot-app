@IsTest
private class Cue_MultiUserReportsEmail_Test {

	private static void generatedInsert(SObject record){
		Database.DMLOptions options = new Database.DMLOptions();
		options.DuplicateRuleHeader.allowSave = true;
		Database.insert(record, options);
	}

	private static void generatedUpdate(SObject record){
		Database.DMLOptions options = new Database.DMLOptions();
		options.DuplicateRuleHeader.allowSave = true;
		Database.update(record, options);
	}

	@testSetup
	static void setup(){
	}

	@IsTest
	static void test_escapeXml(){
		// ===== Scenario 1 : Default =====
		String s1 = 'Test';

		// ===== Scenario 2 : Default_s_NotNull =====
		String s2 = 'Test Value';

		// ===== Scenario 3 : Default_s_Null =====
		String s3 = null;

		Test.startTest();
		// Scenario 1 : Default
		String result1 = Cue_MultiUserReportsEmail.escapeXml(s1);
		// Scenario 2 : Default_s_NotNull
		String result2 = Cue_MultiUserReportsEmail.escapeXml(s2);
		// Scenario 3 : Default_s_Null
		String result3 = Cue_MultiUserReportsEmail.escapeXml(s3);
		Test.stopTest();

		// Assertions : Scenario 1
		System.assertNotEquals(null, result1, 'Result should not be null');

		// Assertions : Scenario 2
		System.assertNotEquals(null, result2, 'Result should not be null');

		// Assertions : Scenario 3
		System.assertNotEquals(null, result3, 'Result should not be null');

	}
	@IsTest
	static void test_buildWorksheetXml(){
		// ===== Scenario 1 : Default =====
		String sheetName1 = 'Test';

		List<List<String>> table1 = new List<List<String>>();

		Test.startTest();
		// Scenario 1 : Default
		String result1 = Cue_MultiUserReportsEmail.buildWorksheetXml(sheetName1, table1);
		Test.stopTest();

		// Assertions : Scenario 1
		System.assertNotEquals(null, result1, 'Result should not be null');

	}
	@IsTest
	static void test_buildWorkbookXml(){
		// ===== Scenario 1 : Default =====
		List<List<String>> userRows1 = new List<List<String>>();

		List<List<String>> permissionRows1 = new List<List<String>>();

		List<List<String>> groupRows1 = new List<List<String>>();

		Test.startTest();
		// Scenario 1 : Default
		String result1 = Cue_MultiUserReportsEmail.buildWorkbookXml(userRows1, permissionRows1, groupRows1);
		Test.stopTest();

		// Assertions : Scenario 1
		System.assertNotEquals(null, result1, 'Result should not be null');

	}
	@IsTest
	static void test_sendReport(){
		// ===== Scenario 1 : Default =====
		List<List<String>> userRows1 = new List<List<String>>();

		List<List<String>> permissionRows1 = new List<List<String>>();

		List<List<String>> groupRows1 = new List<List<String>>();

		Test.startTest();
		// Scenario 1 : Default
		Cue_MultiUserReportsEmail.sendReport(userRows1, permissionRows1, groupRows1);
		Test.stopTest();

		// Assertions : Scenario 1
		// No return value or trackable DML: test verifies the method runs without exception.

	}}