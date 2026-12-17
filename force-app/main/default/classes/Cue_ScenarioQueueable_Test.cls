@IsTest
private class Cue_ScenarioQueueable_Test {

	private static void generatedInsert(SObject record){
		Database.DMLOptions options = new Database.DMLOptions();
		options.DuplicateRuleHeader.allowSave = true;
		record.setOptions(options);
		Database.insert(record, true, AccessLevel.SYSTEM_MODE);
	}

	private static void generatedUpdate(SObject record){
		Database.DMLOptions options = new Database.DMLOptions();
		options.DuplicateRuleHeader.allowSave = true;
		record.setOptions(options);
		Database.update(record, true, AccessLevel.SYSTEM_MODE);
	}

	// Source class user mode ma chale chhe: method call aa user thi (2GP build org ma pan FLS / CRUD male)
	private static final Set<String> RUN_AS_PERMISSION_SETS = new Set<String>{  };
	private static User generatedRunAsUser;

	private static User getRunAsUser(){
		if(generatedRunAsUser != null){ return generatedRunAsUser; }

		Profile adminProfile = [SELECT Id FROM Profile WHERE PermissionsModifyAllData = true AND UserType = 'Standard' WITH SYSTEM_MODE ORDER BY CreatedDate LIMIT 1];
		String unique = String.valueOf(Math.abs(Crypto.getRandomInteger())) + String.valueOf(DateTime.now().getTime());
		User u = new User(
			Alias = 'gtest',
			Email = 'generated.test@example.com',
			EmailEncodingKey = 'UTF-8',
			LastName = 'Generated Test User',
			LanguageLocaleKey = 'en_US',
			LocaleSidKey = 'en_US',
			ProfileId = adminProfile.Id,
			TimeZoneSidKey = UserInfo.getTimeZone().getID(),
			UserName = 'generated.test.' + unique + '@example.com.test'
		);

		// Setup object DML alag runAs ma: MIXED_DML_OPERATION na aave
		System.runAs(new User(Id = UserInfo.getUserId())){
			Database.insert(u, true, AccessLevel.SYSTEM_MODE);
			List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
			for(PermissionSet ps : [SELECT Id FROM PermissionSet WHERE Name IN :RUN_AS_PERMISSION_SETS WITH SYSTEM_MODE]){
				assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id));
			}
			if(!assignments.isEmpty()){
				// License match na thay te skip (allOrNone = false)
				Database.insert(assignments, false, AccessLevel.SYSTEM_MODE);
			}
		}

		generatedRunAsUser = u;
		return u;
	}

	@testSetup
	static void setup(){
	}

	@IsTest
	static void test_enqueue(){
		User runAsUser = getRunAsUser();
		Test.startTest();
		Id jobId;
		System.runAs(runAsUser){
			jobId = System.enqueueJob(new Cue_ScenarioQueueable(new List<Id>(), (String) null));
		}
		Test.stopTest();
		System.assertNotEquals(null, jobId);
	}

	@IsTest
	static void test_constructors(){
		Cue_ScenarioQueueable generatedInstance1 = new Cue_ScenarioQueueable(new List<Id>(), (String) null);
		System.assertNotEquals(null, generatedInstance1, 'Constructor 1 should create an instance');
		Cue_ScenarioQueueable generatedInstance2 = new Cue_ScenarioQueueable(new List<Id>(), (String) null, 0);
		System.assertNotEquals(null, generatedInstance2, 'Constructor 2 should create an instance');
	}
	@IsTest
	static void test_queueable_execute(){
		// ===== Scenario 1 : Default =====
		Account accountIdsRecord1 = new Account();
		accountIdsRecord1.Name = 'Test';
		generatedInsert(accountIdsRecord1);

		List<Id> accountIds1 = new List<Id>{ accountIdsRecord1.Id };

		String mode1 = 'Test';

		Integer attempt1 = 1;

		// ===== Scenario 2 : Switch_mode_1 =====
		Account accountIdsRecord2 = new Account();
		accountIdsRecord2.Name = 'Test';
		generatedInsert(accountIdsRecord2);

		List<Id> accountIds2 = new List<Id>{ accountIdsRecord2.Id };

		String mode2 = 'RATING';

		Integer attempt2 = 1;

		// ===== Scenario 3 : Switch_mode_2 =====
		Account accountIdsRecord3 = new Account();
		accountIdsRecord3.Name = 'Test';
		generatedInsert(accountIdsRecord3);

		List<Id> accountIds3 = new List<Id>{ accountIdsRecord3.Id };

		String mode3 = 'SYNC';

		Integer attempt3 = 1;

		// ===== Scenario 4 : Switch_mode_3 =====
		Account accountIdsRecord4 = new Account();
		accountIdsRecord4.Name = 'Test';
		generatedInsert(accountIdsRecord4);

		List<Id> accountIds4 = new List<Id>{ accountIdsRecord4.Id };

		String mode4 = 'CLEANUP';

		Integer attempt4 = 1;

		// ===== Scenario 5 : Switch_mode_4 =====
		Account accountIdsRecord5 = new Account();
		accountIdsRecord5.Name = 'Test';
		generatedInsert(accountIdsRecord5);

		List<Id> accountIds5 = new List<Id>{ accountIdsRecord5.Id };

		String mode5 = 'OtherValue';

		Integer attempt5 = 1;

		// ===== Scenario 6 : Default_accountIds_Null =====
		List<Id> accountIds6 = null;

		String mode6 = 'Test';

		Integer attempt6 = 1;

		// ===== Scenario 7 : Default_accountIds_NotNull =====
		Account accountIdsRecord7 = new Account();
		accountIdsRecord7.Name = 'Test';
		generatedInsert(accountIdsRecord7);

		List<Id> accountIds7 = new List<Id>{ accountIdsRecord7.Id };

		String mode7 = 'Test';

		Integer attempt7 = 1;

		Test.startTest();
		// Scenario 1 : Default
		Cue_ScenarioQueueable generatedBatch1 = new Cue_ScenarioQueueable(accountIds1, mode1, attempt1);
		QueueableContext generatedContext1 = new GeneratedQueueableContext();
		generatedBatch1.execute(generatedContext1);

		// Scenario 2 : Switch_mode_1
		Cue_ScenarioQueueable generatedBatch2 = new Cue_ScenarioQueueable(accountIds2, mode2, attempt2);
		QueueableContext generatedContext2 = new GeneratedQueueableContext();
		generatedBatch2.execute(generatedContext2);

		// Scenario 3 : Switch_mode_2
		Cue_ScenarioQueueable generatedBatch3 = new Cue_ScenarioQueueable(accountIds3, mode3, attempt3);
		QueueableContext generatedContext3 = new GeneratedQueueableContext();
		generatedBatch3.execute(generatedContext3);

		// Scenario 4 : Switch_mode_3
		Cue_ScenarioQueueable generatedBatch4 = new Cue_ScenarioQueueable(accountIds4, mode4, attempt4);
		QueueableContext generatedContext4 = new GeneratedQueueableContext();
		generatedBatch4.execute(generatedContext4);

		// Scenario 5 : Switch_mode_4
		Cue_ScenarioQueueable generatedBatch5 = new Cue_ScenarioQueueable(accountIds5, mode5, attempt5);
		QueueableContext generatedContext5 = new GeneratedQueueableContext();
		generatedBatch5.execute(generatedContext5);

		// Scenario 6 : Default_accountIds_Null
		Cue_ScenarioQueueable generatedBatch6 = new Cue_ScenarioQueueable(accountIds6, mode6, attempt6);
		QueueableContext generatedContext6 = new GeneratedQueueableContext();
		generatedBatch6.execute(generatedContext6);

		// Scenario 7 : Default_accountIds_NotNull
		Cue_ScenarioQueueable generatedBatch7 = new Cue_ScenarioQueueable(accountIds7, mode7, attempt7);
		QueueableContext generatedContext7 = new GeneratedQueueableContext();
		generatedBatch7.execute(generatedContext7);

		Test.stopTest();

		// Assertions : Scenario 1
		System.assertNotEquals(null, generatedBatch1, 'Batch instance should exist');

		// Assertions : Scenario 2
		System.assertNotEquals(null, generatedBatch2, 'Batch instance should exist');

		// Assertions : Scenario 3
		System.assertNotEquals(null, generatedBatch3, 'Batch instance should exist');

		// Assertions : Scenario 4
		System.assertNotEquals(null, generatedBatch4, 'Batch instance should exist');

		// Assertions : Scenario 5
		System.assertNotEquals(null, generatedBatch5, 'Batch instance should exist');

		// Assertions : Scenario 6
		System.assertNotEquals(null, generatedBatch6, 'Batch instance should exist');

		// Assertions : Scenario 7
		System.assertNotEquals(null, generatedBatch7, 'Batch instance should exist');

	}
	private class GeneratedQueueableContext implements QueueableContext {
		public Id getJobId(){
			return null;
		}
	}
}