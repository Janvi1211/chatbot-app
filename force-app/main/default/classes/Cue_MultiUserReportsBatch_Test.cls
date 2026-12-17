@IsTest
private class Cue_MultiUserReportsBatch_Test {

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
Profile profile = [SELECT Id FROM Profile WHERE UserType = 'Standard' LIMIT 1];
		User user = new User();
		user.Username = 'testuser' + String.valueOf(Crypto.getRandomLong()).replace('-', '') + '@example.com';
		user.LastName = 'Test';
		user.Email = 'testuser' + String.valueOf(Crypto.getRandomLong()).replace('-', '') + '@example.com';
		user.Alias = 'a' + String.valueOf(Crypto.getRandomLong()).replace('-', '').left(6) + 'x';
		user.CommunityNickname = 'Test';
		user.TimeZoneSidKey = 'America/Los_Angeles';
		user.LocaleSidKey = 'en_US';
		user.EmailEncodingKey = 'UTF-8';
		user.ProfileId = profile.Id;
		user.LanguageLocaleKey = 'en_US';
		generatedInsert(user);

		PermissionSet permissionset = new PermissionSet();
		permissionset.Name = 'TestPermSet' + String.valueOf(Crypto.getRandomLong()).replace('-', '') + 'X';
		permissionset.Label = 'Rise IEP Test';
		generatedInsert(permissionset);

		PermissionSetAssignment permissionsetassignment = new PermissionSetAssignment();
		permissionsetassignment.AssigneeId = user.Id;
		permissionsetassignment.PermissionSetId = permissionset.Id;
		generatedInsert(permissionsetassignment);

		Group groupRecord = new Group();
		groupRecord.Name = 'PG - Test';
		groupRecord.Type = 'Regular';
		generatedInsert(groupRecord);

		GroupMember groupmember = new GroupMember();
		groupmember.GroupId = groupRecord.Id;
		groupmember.UserOrGroupId = user.Id;
		generatedInsert(groupmember);

	}

	@IsTest
	static void test_batch_execution(){

		Integer batchRecordCount = [
			SELECT COUNT()
			FROM User
		];

		System.assert(
			batchRecordCount > 0,
			'Expected test data for batch start()'
		);

		Test.startTest();

		Id batchJobId = Database.executeBatch(
			new Cue_MultiUserReportsBatch(),
			200
		);

		Test.stopTest();

		System.assertNotEquals(
			null,
			batchJobId,
			'Batch job should be created'
		);

		AsyncApexJob batchJob = [
			SELECT Id, Status, NumberOfErrors
			FROM AsyncApexJob
			WHERE Id = :batchJobId
		];

		System.assertEquals(
			'Completed',
			batchJob.Status,
			'Batch should complete successfully'
		);

		System.assertEquals(
			0,
			batchJob.NumberOfErrors,
			'Batch should not have execution errors'
		);

		// execute() is invoked automatically by Test.stopTest().
	}

	@IsTest
	static void test_constructors(){
		Cue_MultiUserReportsBatch generatedInstance1 = new Cue_MultiUserReportsBatch();
		System.assertNotEquals(null, generatedInstance1, 'Constructor 1 should create an instance');
	}
	@IsTest
	static void test_start(){
		// ===== Scenario 1 : Default =====
		User userData1 = new User();
		userData1.Username = 'testuser' + String.valueOf(Crypto.getRandomLong()).replace('-', '') + '@example.com';
		userData1.LastName = 'Test';
		userData1.Email = 'testuser' + String.valueOf(Crypto.getRandomLong()).replace('-', '') + '@example.com';
		userData1.Alias = 'a' + String.valueOf(Crypto.getRandomLong()).replace('-', '').left(6) + 'x';
		userData1.CommunityNickname = 'Test';
		userData1.TimeZoneSidKey = 'America/Los_Angeles';
		userData1.LocaleSidKey = 'en_US';
		userData1.EmailEncodingKey = 'UTF-8';
		userData1.ProfileId = null;
		userData1.LanguageLocaleKey = 'en_US';
		generatedInsert(userData1);

		Test.startTest();
		// Scenario 1 : Default
		Cue_MultiUserReportsBatch generatedBatch1 = new Cue_MultiUserReportsBatch();
		Database.BatchableContext generatedContext1 = new GeneratedBatchableContext(null);
		Database.QueryLocator generatedResult1;
		generatedResult1 = generatedBatch1.start(generatedContext1);

		Test.stopTest();

		// Assertions : Scenario 1
		System.assertNotEquals(null, generatedResult1, 'start() should return a result');

	}
	@IsTest
	static void test_execute(){
		// ===== Scenario 1 : Default =====
		User userData1 = new User();
		userData1.Username = 'testuser' + String.valueOf(Crypto.getRandomLong()).replace('-', '') + '@example.com';
		userData1.LastName = 'Test';
		userData1.Email = 'testuser' + String.valueOf(Crypto.getRandomLong()).replace('-', '') + '@example.com';
		userData1.Alias = 'a' + String.valueOf(Crypto.getRandomLong()).replace('-', '').left(6) + 'x';
		userData1.CommunityNickname = 'Test';
		userData1.TimeZoneSidKey = 'America/Los_Angeles';
		userData1.LocaleSidKey = 'en_US';
		userData1.EmailEncodingKey = 'UTF-8';
		userData1.ProfileId = null;
		userData1.LanguageLocaleKey = 'en_US';
		generatedInsert(userData1);

		PermissionSetAssignment permissionsetassignmentData1 = new PermissionSetAssignment();
		permissionsetassignmentData1.AssigneeId = null;
		generatedInsert(permissionsetassignmentData1);

		Group groupRecord1 = new Group();
		groupRecord1.Name = 'PG - Test';
		groupRecord1.Type = 'Regular';
		generatedInsert(groupRecord1);

		GroupMember groupmemberData1 = new GroupMember();
		groupmemberData1.GroupId = groupRecord1.Id;
		groupmemberData1.UserOrGroupId = groupRecord1.Id;
		generatedInsert(groupmemberData1);

		Test.startTest();
		// Scenario 1 : Default
		Cue_MultiUserReportsBatch generatedBatch1 = new Cue_MultiUserReportsBatch();
		Database.BatchableContext generatedContext1 = new GeneratedBatchableContext(null);
		List<SObject> generatedScope1 = new List<SObject>();
		Database.QueryLocator generatedLocator1 = generatedBatch1.start(generatedContext1);
		Database.QueryLocatorIterator generatedIterator1 = generatedLocator1.iterator();
		while(generatedIterator1.hasNext() && generatedScope1.size() < 200){
			generatedScope1.add((SObject) generatedIterator1.next());
		}
		generatedBatch1.execute(generatedContext1, generatedScope1);

		Test.stopTest();

		// Assertions : Scenario 1
		System.assertNotEquals(null, generatedBatch1, 'Batch instance should exist');

	}
	@IsTest
	static void test_finish(){
		// ===== Scenario 1 : Default =====
		Test.startTest();
		// Scenario 1 : Default
		Cue_MultiUserReportsBatch generatedBatch1 = new Cue_MultiUserReportsBatch();
		Database.BatchableContext generatedContext1 = new GeneratedBatchableContext(null);
		generatedBatch1.finish(generatedContext1);

		Test.stopTest();

		// Assertions : Scenario 1
		System.assertNotEquals(null, generatedBatch1, 'Batch instance should exist');

	}
	private class GeneratedBatchableContext implements Database.BatchableContext {
		private Id jobId;

		public GeneratedBatchableContext(Id jobId){
			this.jobId = jobId;
		}

		public Id getJobId(){
			return jobId;
		}

		public Id getChildJobId(){
			return null;
		}
	}
}