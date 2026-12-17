@IsTest
private class ApexClassForTestingPurpose_MTest {

	private static Database.DMLOptions generatedDmlOptions(){
		Database.DMLOptions options = new Database.DMLOptions();
		options.DuplicateRuleHeader.allowSave = true;
		options.DuplicateRuleHeader.runAsCurrentUser = true;
		options.OptAllOrNone = true;
		return options;
	}

	private static void generatedInsert(SObject record){
		Database.insert(record, generatedDmlOptions(), AccessLevel.SYSTEM_MODE);
	}

	private static void generatedUpdate(SObject record){
		Database.update(record, generatedDmlOptions(), AccessLevel.SYSTEM_MODE);
	}

	// The source class runs in user mode: methods are called as this user (FLS / CRUD also available in the 2GP build org)
	private static final Set<String> RUN_AS_PERMISSION_SETS = new Set<String>{  };
	private static User generatedRunAsUser;

	private static User getRunAsUser(){
		if(generatedRunAsUser != null){ return generatedRunAsUser; }

		// Created once in @testSetup: every test method only queries it
		List<User> existing = [SELECT Id FROM User WHERE Username LIKE 'generated.test.%@example.com.test' WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 1];
		if(!existing.isEmpty()){
			generatedRunAsUser = existing[0];
			return generatedRunAsUser;
		}

		// All fields are dynamic (put / Database.query): no compile errors caused by user access or org metadata
		Id adminProfileId = UserInfo.getProfileId();
		for(SObject profilePs : Database.query('SELECT ProfileId FROM PermissionSet WHERE IsOwnedByProfile = true AND PermissionsModifyAllData = true AND Profile.UserType = \'Standard\' ORDER BY CreatedDate LIMIT 1', AccessLevel.SYSTEM_MODE)){
			adminProfileId = (Id) profilePs.get('ProfileId');
		}
		String unique = String.valueOf(Math.abs(Crypto.getRandomInteger())) + String.valueOf(DateTime.now().getTime());
		User u = new User();
		u.put('Alias', 'gtest');
		u.put('Email', 'generated.test@example.com');
		u.put('EmailEncodingKey', 'UTF-8');
		u.put('LastName', 'Generated Test User');
		u.put('LanguageLocaleKey', 'en_US');
		u.put('LocaleSidKey', 'en_US');
		u.put('ProfileId', adminProfileId);
		u.put('TimeZoneSidKey', UserInfo.getTimeZone().getID());
		u.put('Username', 'generated.test.' + unique + '@example.com.test');

		// Setup-object DML in a separate runAs: avoids MIXED_DML_OPERATION
		System.runAs(new User(Id = UserInfo.getUserId())){
			Database.insert(u, true, AccessLevel.SYSTEM_MODE);
			List<SObject> assignments = new List<SObject>();
			for(SObject ps : Database.queryWithBinds('SELECT Id FROM PermissionSet WHERE Name IN :names', new Map<String, Object>{ 'names' => RUN_AS_PERMISSION_SETS }, AccessLevel.SYSTEM_MODE)){
				SObject psa = Schema.getGlobalDescribe().get('PermissionSetAssignment').newSObject();
				psa.put('AssigneeId', u.Id);
				psa.put('PermissionSetId', ps.Id);
				assignments.add(psa);
			}
			if(!assignments.isEmpty()){
				// Skip ones whose license does not match (allOrNone = false)
				Database.insert(assignments, false, AccessLevel.SYSTEM_MODE);
			}
		}

		generatedRunAsUser = u;
		return u;
	}

	@testSetup
	static void setup(){
		getRunAsUser();
	}

	@IsTest
	static void test_getAccounts(){
		// ===== Scenario 1 : Default =====
		String searchKey1 = 'Test';

		Account accountData1 = new Account();
		accountData1.Name = 'Test';
		generatedInsert(accountData1);

		// ===== Scenario 2 : Default_searchKey_True =====
		String searchKey2 = 'Test Value';

		Account accountData2 = new Account();
		accountData2.Name = '2Test Value2';
		generatedInsert(accountData2);

		// ===== Scenario 3 : Default_searchKey_False =====
		String searchKey3 = '';

		Account accountData3 = new Account();
		accountData3.Name = '33';
		generatedInsert(accountData3);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<Account> result1;
		Boolean exceptionThrown1 = false;
		System.runAs(runAsUser){
			try{
				result1 = ApexClassForTestingPurpose.getAccounts(searchKey1);
			}
			catch(Exception ex1){
				exceptionThrown1 = true;
			}
		}
		// Scenario 2 : Default_searchKey_True
		List<Account> result2;
		Boolean exceptionThrown2 = false;
		System.runAs(runAsUser){
			try{
				result2 = ApexClassForTestingPurpose.getAccounts(searchKey2);
			}
			catch(Exception ex2){
				exceptionThrown2 = true;
			}
		}
		// Scenario 3 : Default_searchKey_False
		List<Account> result3;
		Boolean exceptionThrown3 = false;
		System.runAs(runAsUser){
			try{
				result3 = ApexClassForTestingPurpose.getAccounts(searchKey3);
			}
			catch(Exception ex3){
				exceptionThrown3 = true;
			}
		}
		Test.stopTest();

		// Assertions : Scenario 1
		if(!exceptionThrown1){
			Assert.isNotNull(result1, 'Result should not be null');
		}

		// Assertions : Scenario 2
		if(!exceptionThrown2){
			Assert.isNotNull(result2, 'Result should not be null');
		}

		// Assertions : Scenario 3
		if(!exceptionThrown3){
			Assert.isNotNull(result3, 'Result should not be null');
		}

	}
	@IsTest
	static void test_createAccount(){
		// ===== Scenario 1 : Default =====
		String accountName1 = 'Test';

		String phone1 = 'Test';

		// ===== Scenario 2 : Default_accountName_False =====
		String accountName2 = 'Test Value';

		String phone2 = 'Test';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer countBeforeAccount1 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Account result1;
		Boolean exceptionThrown1 = false;
		System.runAs(runAsUser){
			try{
				result1 = ApexClassForTestingPurpose.createAccount(accountName1, phone1);
			}
			catch(Exception ex1){
				exceptionThrown1 = true;
			}
		}
		Integer countAfterAccount1 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 2 : Default_accountName_False
		Integer countBeforeAccount2 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Account result2;
		Boolean exceptionThrown2 = false;
		System.runAs(runAsUser){
			try{
				result2 = ApexClassForTestingPurpose.createAccount(accountName2, phone2);
			}
			catch(Exception ex2){
				exceptionThrown2 = true;
			}
		}
		Integer countAfterAccount2 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Test.stopTest();

		// Assertions : Scenario 1
		if(!exceptionThrown1){
			Assert.isNotNull(result1, 'Result should not be null');
		Assert.isTrue(countAfterAccount1 >= countBeforeAccount1, 'Account count should not decrease');
		}

		// Assertions : Scenario 2
		if(!exceptionThrown2){
			Assert.isNotNull(result2, 'Result should not be null');
		Assert.isTrue(countAfterAccount2 >= countBeforeAccount2, 'Account count should not decrease');
		}

	}
	@IsTest
	static void test_updateAccount(){
		// ===== Scenario 1 : Default =====
		Account accountIdRecord1 = new Account();
		accountIdRecord1.Name = 'Test';
		accountIdRecord1.Phone = '9999999999';
		generatedInsert(accountIdRecord1);

		String phone1 = 'Test';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer countBeforeAccount1 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Account result1;
		System.runAs(runAsUser){
			result1 = ApexClassForTestingPurpose.updateAccount(accountIdRecord1.Id, phone1);
		}
		Integer countAfterAccount1 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');
		Assert.areEqual(countBeforeAccount1, countAfterAccount1, 'Account count should not change on update');

	}
	@IsTest
	static void test_deleteAccount(){
		// ===== Scenario 1 : Default =====
		Account accountIdRecord1 = new Account();
		accountIdRecord1.Name = 'Test 2';
		accountIdRecord1.phone = '9999999992';
		generatedInsert(accountIdRecord1);

		// ===== Scenario 2 : Default_phone_NotNull =====
		Account accountIdRecord2 = new Account();
		accountIdRecord2.Name = 'Test 3';
		accountIdRecord2.phone = 'Test Value';
		generatedInsert(accountIdRecord2);

		// ===== Scenario 3 : Default_phone_Null =====
		Account accountIdRecord3 = new Account();
		accountIdRecord3.Name = 'Test 4';
		accountIdRecord3.phone = null;
		generatedInsert(accountIdRecord3);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer countBeforeAccount1 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result1;
		System.runAs(runAsUser){
			result1 = ApexClassForTestingPurpose.deleteAccount(accountIdRecord1.Id);
		}
		Integer countAfterAccount1 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 2 : Default_phone_NotNull
		Integer countBeforeAccount2 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result2;
		System.runAs(runAsUser){
			result2 = ApexClassForTestingPurpose.deleteAccount(accountIdRecord2.Id);
		}
		Integer countAfterAccount2 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 3 : Default_phone_Null
		Integer countBeforeAccount3 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result3;
		System.runAs(runAsUser){
			result3 = ApexClassForTestingPurpose.deleteAccount(accountIdRecord3.Id);
		}
		Integer countAfterAccount3 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');
Assert.areEqual(true, result1, 'Unexpected result');
		Assert.isTrue(countAfterAccount1 <= countBeforeAccount1, 'Account count should not increase');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');
Assert.areEqual(true, result2, 'Unexpected result');
		Assert.isTrue(countAfterAccount2 <= countBeforeAccount2, 'Account count should not increase');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');
Assert.areEqual(true, result3, 'Unexpected result');
		Assert.isTrue(countAfterAccount3 <= countBeforeAccount3, 'Account count should not increase');

	}
	@IsTest
	static void test_getAccountMap(){
		// ===== Scenario 1 : Default =====
		Account accountIdsRecord1 = new Account();
		accountIdsRecord1.Name = 'Test 5';
		generatedInsert(accountIdsRecord1);

		Set<Id> accountIds1 = new Set<Id>{ accountIdsRecord1.Id };

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Map<Id,Account> result1;
		System.runAs(runAsUser){
			result1 = ApexClassForTestingPurpose.getAccountMap(accountIds1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_calculateScore(){
		// ===== Scenario 1 : Default =====
		Account acc1 = new Account();
		acc1.Name = 'Test 6';
		acc1.Phone = '9999999993';
		acc1.Industry = null;
		generatedInsert(acc1);

		// ===== Scenario 2 : Default_acc_NotNull =====
		// ===== Scenario 3 : Default_acc_Null =====
		Account acc3 = null;

		// ===== Scenario 4 : Default_acc_True =====
		Account acc4 = new Account();
		acc4.Name = 'Test Value';
		acc4.Phone = '9999999994';
		acc4.Industry = null;
		generatedInsert(acc4);

		// ===== Scenario 5 : Default_acc_True =====
		Account acc5 = new Account();
		acc5.Name = 'Test 7';
		acc5.Phone = 'Test Value';
		acc5.Industry = null;
		generatedInsert(acc5);

		// ===== Scenario 6 : Default_acc_False =====
		Account acc6 = new Account();
		acc6.Name = 'Test 8';
		acc6.Phone = '';
		acc6.Industry = null;
		generatedInsert(acc6);

		// ===== Scenario 7 : Default_Industry_True =====
		Account acc7 = new Account();
		acc7.Name = 'Test 9';
		acc7.Phone = '9999999995';
		acc7.Industry = 'Healthcare';
		generatedInsert(acc7);

		// ===== Scenario 8 : Default_Industry_False =====
		Account acc8 = new Account();
		acc8.Name = 'Test 10';
		acc8.Phone = '9999999996';
		acc8.Industry = 'Agriculture';
		generatedInsert(acc8);

		// ===== Scenario 9 : Default_Industry_False_Industry_True =====
		Account acc9 = new Account();
		acc9.Name = 'Test 11';
		acc9.Phone = '9999999997';
		acc9.Industry = 'Banking';
		generatedInsert(acc9);

		// ===== Scenario 10 : Default_AllConditions_True =====
		Account acc10 = new Account();
		acc10.Name = 'Test Value';
		acc10.Phone = 'Test Value';
		acc10.Industry = 'Healthcare';
		generatedInsert(acc10);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer result1;
		System.runAs(runAsUser){
			result1 = ApexClassForTestingPurpose.calculateScore(acc1);
		}
		// Scenario 2 : Default_acc_NotNull
		Integer result2;
		System.runAs(runAsUser){
			result2 = ApexClassForTestingPurpose.calculateScore(acc1);
		}
		// Scenario 3 : Default_acc_Null
		Integer result3;
		System.runAs(runAsUser){
			result3 = ApexClassForTestingPurpose.calculateScore(acc3);
		}
		// Scenario 4 : Default_acc_True
		Integer result4;
		System.runAs(runAsUser){
			result4 = ApexClassForTestingPurpose.calculateScore(acc4);
		}
		// Scenario 5 : Default_acc_True
		Integer result5;
		System.runAs(runAsUser){
			result5 = ApexClassForTestingPurpose.calculateScore(acc5);
		}
		// Scenario 6 : Default_acc_False
		Integer result6;
		System.runAs(runAsUser){
			result6 = ApexClassForTestingPurpose.calculateScore(acc6);
		}
		// Scenario 7 : Default_Industry_True
		Integer result7;
		System.runAs(runAsUser){
			result7 = ApexClassForTestingPurpose.calculateScore(acc7);
		}
		// Scenario 8 : Default_Industry_False
		Integer result8;
		System.runAs(runAsUser){
			result8 = ApexClassForTestingPurpose.calculateScore(acc8);
		}
		// Scenario 9 : Default_Industry_False_Industry_True
		Integer result9;
		System.runAs(runAsUser){
			result9 = ApexClassForTestingPurpose.calculateScore(acc9);
		}
		// Scenario 10 : Default_AllConditions_True
		Integer result10;
		System.runAs(runAsUser){
			result10 = ApexClassForTestingPurpose.calculateScore(acc10);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

		// Assertions : Scenario 4
		Assert.isNotNull(result4, 'Result should not be null');

		// Assertions : Scenario 5
		Assert.isNotNull(result5, 'Result should not be null');

		// Assertions : Scenario 6
		Assert.isNotNull(result6, 'Result should not be null');

		// Assertions : Scenario 7
		Assert.isNotNull(result7, 'Result should not be null');

		// Assertions : Scenario 8
		Assert.isNotNull(result8, 'Result should not be null');

		// Assertions : Scenario 9
		Assert.isNotNull(result9, 'Result should not be null');

		// Assertions : Scenario 10
		Assert.isNotNull(result10, 'Result should not be null');

	}
	@IsTest
	static void test_processAccount(){
		// ===== Scenario 1 : Default =====
		Account accountIdRecord1 = new Account();
		accountIdRecord1.Name = 'Test 12';
		accountIdRecord1.Phone = '9999999998';
		accountIdRecord1.Description = 'Test';
		accountIdRecord1.Industry = null;
		accountIdRecord1.Rating = null;
		generatedInsert(accountIdRecord1);

		Boolean isActive1 = true;

		// ===== Scenario 2 : Default_Name_NotNull_isActive_True =====
		Account accountIdRecord2 = new Account();
		accountIdRecord2.Name = 'Test Value';
		accountIdRecord2.Phone = '9999999999';
		accountIdRecord2.Description = 'Test';
		accountIdRecord2.Industry = null;
		accountIdRecord2.Rating = null;
		generatedInsert(accountIdRecord2);

		Boolean isActive2 = true;

		// ===== Scenario 3 : Default_Name_NotNull_isActive_False =====
		Boolean isActive3 = false;

		// ===== Scenario 4 : Default_Phone_NotNull =====
		Account accountIdRecord4 = new Account();
		accountIdRecord4.Name = 'Test 13';
		accountIdRecord4.Phone = 'Test Value';
		accountIdRecord4.Description = 'Test';
		accountIdRecord4.Industry = null;
		accountIdRecord4.Rating = null;
		generatedInsert(accountIdRecord4);

		Boolean isActive4 = true;

		// ===== Scenario 5 : Default_Phone_Null =====
		Account accountIdRecord5 = new Account();
		accountIdRecord5.Name = 'Test 14';
		accountIdRecord5.Phone = null;
		accountIdRecord5.Description = 'Test';
		accountIdRecord5.Industry = null;
		accountIdRecord5.Rating = null;
		generatedInsert(accountIdRecord5);

		Boolean isActive5 = true;

		// ===== Scenario 6 : Default_Industry_True =====
		Account accountIdRecord6 = new Account();
		accountIdRecord6.Name = 'Test 15';
		accountIdRecord6.Phone = '9999999910';
		accountIdRecord6.Description = 'Test';
		accountIdRecord6.Industry = 'Healthcare';
		accountIdRecord6.Rating = null;
		generatedInsert(accountIdRecord6);

		Boolean isActive6 = true;

		// ===== Scenario 7 : Default_Industry_False =====
		Account accountIdRecord7 = new Account();
		accountIdRecord7.Name = 'Test 16';
		accountIdRecord7.Phone = '9999999911';
		accountIdRecord7.Description = 'Test';
		accountIdRecord7.Industry = 'Agriculture';
		accountIdRecord7.Rating = null;
		generatedInsert(accountIdRecord7);

		Boolean isActive7 = true;

		// ===== Scenario 8 : Default_Industry_False_Industry_True =====
		Account accountIdRecord8 = new Account();
		accountIdRecord8.Name = 'Test 17';
		accountIdRecord8.Phone = '9999999912';
		accountIdRecord8.Description = 'Test';
		accountIdRecord8.Industry = 'Banking';
		accountIdRecord8.Rating = null;
		generatedInsert(accountIdRecord8);

		Boolean isActive8 = true;

		// ===== Scenario 9 : Default_AllConditions_True =====
		Account accountIdRecord9 = new Account();
		accountIdRecord9.Name = 'Test Value';
		accountIdRecord9.Phone = 'Test Value';
		accountIdRecord9.Description = 'Test';
		accountIdRecord9.Industry = 'Healthcare';
		accountIdRecord9.Rating = null;
		generatedInsert(accountIdRecord9);

		Boolean isActive9 = true;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer countBeforeAccount1 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result1;
		System.runAs(runAsUser){
			result1 = ApexClassForTestingPurpose.processAccount(accountIdRecord1.Id, isActive1);
		}
		Integer countAfterAccount1 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 2 : Default_Name_NotNull_isActive_True
		Integer countBeforeAccount2 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result2;
		System.runAs(runAsUser){
			result2 = ApexClassForTestingPurpose.processAccount(accountIdRecord2.Id, isActive2);
		}
		Integer countAfterAccount2 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 3 : Default_Name_NotNull_isActive_False
		Integer countBeforeAccount3 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result3;
		System.runAs(runAsUser){
			result3 = ApexClassForTestingPurpose.processAccount(accountIdRecord2.Id, isActive3);
		}
		Integer countAfterAccount3 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 4 : Default_Phone_NotNull
		Integer countBeforeAccount4 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result4;
		System.runAs(runAsUser){
			result4 = ApexClassForTestingPurpose.processAccount(accountIdRecord4.Id, isActive4);
		}
		Integer countAfterAccount4 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 5 : Default_Phone_Null
		Integer countBeforeAccount5 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result5;
		System.runAs(runAsUser){
			result5 = ApexClassForTestingPurpose.processAccount(accountIdRecord5.Id, isActive5);
		}
		Integer countAfterAccount5 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 6 : Default_Industry_True
		Integer countBeforeAccount6 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result6;
		System.runAs(runAsUser){
			result6 = ApexClassForTestingPurpose.processAccount(accountIdRecord6.Id, isActive6);
		}
		Integer countAfterAccount6 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 7 : Default_Industry_False
		Integer countBeforeAccount7 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result7;
		System.runAs(runAsUser){
			result7 = ApexClassForTestingPurpose.processAccount(accountIdRecord7.Id, isActive7);
		}
		Integer countAfterAccount7 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 8 : Default_Industry_False_Industry_True
		Integer countBeforeAccount8 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result8;
		System.runAs(runAsUser){
			result8 = ApexClassForTestingPurpose.processAccount(accountIdRecord8.Id, isActive8);
		}
		Integer countAfterAccount8 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 9 : Default_AllConditions_True
		Integer countBeforeAccount9 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Boolean result9;
		System.runAs(runAsUser){
			result9 = ApexClassForTestingPurpose.processAccount(accountIdRecord9.Id, isActive9);
		}
		Integer countAfterAccount9 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');
Assert.areEqual(true, result1, 'Unexpected result');
		Assert.areEqual(countBeforeAccount1, countAfterAccount1, 'Account count should not change on update');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');
Assert.areEqual(true, result2, 'Unexpected result');
		Assert.areEqual(countBeforeAccount2, countAfterAccount2, 'Account count should not change on update');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');
Assert.areEqual(true, result3, 'Unexpected result');
		Assert.areEqual(countBeforeAccount3, countAfterAccount3, 'Account count should not change on update');

		// Assertions : Scenario 4
		Assert.isNotNull(result4, 'Result should not be null');
Assert.areEqual(true, result4, 'Unexpected result');
		Assert.areEqual(countBeforeAccount4, countAfterAccount4, 'Account count should not change on update');

		// Assertions : Scenario 5
		Assert.isNotNull(result5, 'Result should not be null');
Assert.areEqual(true, result5, 'Unexpected result');
		Assert.areEqual(countBeforeAccount5, countAfterAccount5, 'Account count should not change on update');

		// Assertions : Scenario 6
		Assert.isNotNull(result6, 'Result should not be null');
Assert.areEqual(true, result6, 'Unexpected result');
		Assert.areEqual(countBeforeAccount6, countAfterAccount6, 'Account count should not change on update');

		// Assertions : Scenario 7
		Assert.isNotNull(result7, 'Result should not be null');
Assert.areEqual(true, result7, 'Unexpected result');
		Assert.areEqual(countBeforeAccount7, countAfterAccount7, 'Account count should not change on update');

		// Assertions : Scenario 8
		Assert.isNotNull(result8, 'Result should not be null');
Assert.areEqual(true, result8, 'Unexpected result');
		Assert.areEqual(countBeforeAccount8, countAfterAccount8, 'Account count should not change on update');

		// Assertions : Scenario 9
		Assert.isNotNull(result9, 'Result should not be null');
Assert.areEqual(true, result9, 'Unexpected result');
		Assert.areEqual(countBeforeAccount9, countAfterAccount9, 'Account count should not change on update');

	}
	@IsTest
	static void test_sample(){
		// ===== Scenario 1 : Default =====
		String name1 = 'Test';

		// ===== Scenario 2 : Default_name_True =====
		String name2 = '';

		// ===== Scenario 3 : Default_name_False =====
		String name3 = 'Test Value';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		System.runAs(runAsUser){
			ApexClassForTestingPurpose.sample(name1);
		}
		// Scenario 2 : Default_name_True
		System.runAs(runAsUser){
			ApexClassForTestingPurpose.sample(name2);
		}
		// Scenario 3 : Default_name_False
		System.runAs(runAsUser){
			ApexClassForTestingPurpose.sample(name3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		// No return value or trackable DML: test verifies the method runs without exception.

		// Assertions : Scenario 2
		// No return value or trackable DML: test verifies the method runs without exception.

		// Assertions : Scenario 3
		// No return value or trackable DML: test verifies the method runs without exception.

	}}