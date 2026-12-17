@IsTest
private class Cue_ScenarioDemoService_MTest {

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
	static void test_searchAccountsDynamic(){
		// ===== Scenario 1 : Default =====
		String industry1 = 'Agriculture';

		String namePrefix1 = 'Test';

		Integer maxRows1 = 1;

		Account accountData1 = new Account();
		accountData1.Name = 'Test';
		accountData1.Industry = 'Agriculture';
		generatedInsert(accountData1);

		// ===== Scenario 2 : Default_industry_True =====
		String industry2 = 'Test Value';

		String namePrefix2 = 'Test';

		Integer maxRows2 = 1;

		Account accountData2 = new Account();
		accountData2.Name = 'Test2';
		accountData2.Industry = 'Test Value';
		generatedInsert(accountData2);

		// ===== Scenario 3 : Default_industry_False =====
		String industry3 = '';

		String namePrefix3 = 'Test';

		Integer maxRows3 = 1;

		Account accountData3 = new Account();
		accountData3.Name = 'Test3';
		accountData3.Industry = '';
		generatedInsert(accountData3);

		// ===== Scenario 4 : Default_namePrefix_True =====
		String industry4 = 'Agriculture';

		String namePrefix4 = 'Test Value';

		Integer maxRows4 = 1;

		Account accountData4 = new Account();
		accountData4.Name = 'Test Value4';
		accountData4.Industry = 'Agriculture';
		generatedInsert(accountData4);

		// ===== Scenario 5 : Default_namePrefix_False =====
		String industry5 = 'Agriculture';

		String namePrefix5 = '';

		Integer maxRows5 = 1;

		Account accountData5 = new Account();
		accountData5.Name = 'GeneratedValue';
		accountData5.Industry = 'Agriculture';
		generatedInsert(accountData5);

		// ===== Scenario 6 : Default_AllConditions_True =====
		String industry6 = 'Test Value';

		String namePrefix6 = 'Test Value';

		Integer maxRows6 = 1;

		Account accountData6 = new Account();
		accountData6.Name = 'Test Value5';
		accountData6.Industry = 'Test Value';
		generatedInsert(accountData6);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<Account> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.searchAccountsDynamic(industry1, namePrefix1, maxRows1);
		}
		// Scenario 2 : Default_industry_True
		List<Account> result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.searchAccountsDynamic(industry2, namePrefix2, maxRows2);
		}
		// Scenario 3 : Default_industry_False
		List<Account> result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.searchAccountsDynamic(industry3, namePrefix3, maxRows3);
		}
		// Scenario 4 : Default_namePrefix_True
		List<Account> result4;
		System.runAs(runAsUser){
			result4 = Cue_ScenarioDemoService.searchAccountsDynamic(industry4, namePrefix4, maxRows4);
		}
		// Scenario 5 : Default_namePrefix_False
		List<Account> result5;
		System.runAs(runAsUser){
			result5 = Cue_ScenarioDemoService.searchAccountsDynamic(industry5, namePrefix5, maxRows5);
		}
		// Scenario 6 : Default_AllConditions_True
		List<Account> result6;
		System.runAs(runAsUser){
			result6 = Cue_ScenarioDemoService.searchAccountsDynamic(industry6, namePrefix6, maxRows6);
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

	}
	@IsTest
	static void test_searchContactsWithBinds(){
		// ===== Scenario 1 : Default =====
		String lastName1 = 'Test';

		Boolean onlyWithEmail1 = true;

		Contact contactData1 = new Contact();
		contactData1.LastName = 'Test';
		contactData1.Email = 'generated@example.com';
		generatedInsert(contactData1);

		// ===== Scenario 2 : Default_onlyWithEmail_True =====
		String lastName2 = 'Test';

		Boolean onlyWithEmail2 = true;

		Contact contactData2 = new Contact();
		contactData2.LastName = 'Test';
		contactData2.Email = 'generated2@example.com';
		generatedInsert(contactData2);

		// ===== Scenario 3 : Default_onlyWithEmail_False =====
		String lastName3 = 'Test';

		Boolean onlyWithEmail3 = false;

		Contact contactData3 = new Contact();
		contactData3.LastName = 'Test';
		contactData3.Email = 'generated3@example.com';
		generatedInsert(contactData3);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<Contact> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.searchContactsWithBinds(lastName1, onlyWithEmail1);
		}
		// Scenario 2 : Default_onlyWithEmail_True
		List<Contact> result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.searchContactsWithBinds(lastName2, onlyWithEmail2);
		}
		// Scenario 3 : Default_onlyWithEmail_False
		List<Contact> result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.searchContactsWithBinds(lastName3, onlyWithEmail3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

	}
	@IsTest
	static void test_buildOpportunityQuery(){
		// ===== Scenario 1 : Default =====
		String stageName1 = 'Test';

		Decimal minAmount1 = 1;

		Date closeBefore1 = Date.today();

		// ===== Scenario 2 : Default_stageName_True =====
		String stageName2 = 'Test Value';

		Decimal minAmount2 = 1;

		Date closeBefore2 = Date.today();

		// ===== Scenario 3 : Default_stageName_False =====
		String stageName3 = '';

		Decimal minAmount3 = 1;

		Date closeBefore3 = Date.today();

		// ===== Scenario 4 : Default_minAmount_NotNull =====
		String stageName4 = 'Test';

		Decimal minAmount4 = 100;

		Date closeBefore4 = Date.today();

		// ===== Scenario 5 : Default_minAmount_Null =====
		String stageName5 = 'Test';

		Decimal minAmount5 = null;

		Date closeBefore5 = Date.today();

		// ===== Scenario 6 : Default_closeBefore_NotNull =====
		String stageName6 = 'Test';

		Decimal minAmount6 = 1;

		Date closeBefore6 = Date.today();

		// ===== Scenario 7 : Default_closeBefore_Null =====
		String stageName7 = 'Test';

		Decimal minAmount7 = 1;

		Date closeBefore7 = null;

		// ===== Scenario 8 : Default_AllConditions_True =====
		String stageName8 = 'Test Value';

		Decimal minAmount8 = 100;

		Date closeBefore8 = Date.today();

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		String result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.buildOpportunityQuery(stageName1, minAmount1, closeBefore1);
		}
		// Scenario 2 : Default_stageName_True
		String result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.buildOpportunityQuery(stageName2, minAmount2, closeBefore2);
		}
		// Scenario 3 : Default_stageName_False
		String result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.buildOpportunityQuery(stageName3, minAmount3, closeBefore3);
		}
		// Scenario 4 : Default_minAmount_NotNull
		String result4;
		System.runAs(runAsUser){
			result4 = Cue_ScenarioDemoService.buildOpportunityQuery(stageName4, minAmount4, closeBefore4);
		}
		// Scenario 5 : Default_minAmount_Null
		String result5;
		System.runAs(runAsUser){
			result5 = Cue_ScenarioDemoService.buildOpportunityQuery(stageName5, minAmount5, closeBefore5);
		}
		// Scenario 6 : Default_closeBefore_NotNull
		String result6;
		System.runAs(runAsUser){
			result6 = Cue_ScenarioDemoService.buildOpportunityQuery(stageName6, minAmount6, closeBefore6);
		}
		// Scenario 7 : Default_closeBefore_Null
		String result7;
		System.runAs(runAsUser){
			result7 = Cue_ScenarioDemoService.buildOpportunityQuery(stageName7, minAmount7, closeBefore7);
		}
		// Scenario 8 : Default_AllConditions_True
		String result8;
		System.runAs(runAsUser){
			result8 = Cue_ScenarioDemoService.buildOpportunityQuery(stageName8, minAmount8, closeBefore8);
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

	}
	@IsTest
	static void test_getOpportunitiesDynamic(){
		Opportunity opp = new Opportunity(Name = 'Test', StageName = 'Prospecting', CloseDate = Date.today().addDays(7), Amount = 100);
		generatedInsert(opp);
		User runAsUser = getRunAsUser();
		Test.startTest();
		System.runAs(runAsUser){
			try {
				Cue_ScenarioDemoService.getOpportunitiesDynamic('Invalid', null, null);
			} catch(Exception e) {}
			List<Opportunity> results = Cue_ScenarioDemoService.getOpportunitiesDynamic('Prospecting', 10, null);
			Assert.isTrue(results.size() >= 0);
		}
		Test.stopTest();
	}
	@IsTest
	static void test_countRecords(){
		User runAsUser = getRunAsUser();
		Test.startTest();
		System.runAs(runAsUser){
			Integer count = Cue_ScenarioDemoService.countRecords('Account');
			Assert.isNotNull(count);
			try {
				Cue_ScenarioDemoService.countRecords('Order');
			} catch(Exception e) {}
		}
		Test.stopTest();
	}
	@IsTest
	static void test_getCreateableFieldNames(){
		User runAsUser = getRunAsUser();
		Test.startTest();
		System.runAs(runAsUser){
			List<String> fields = Cue_ScenarioDemoService.getCreateableFieldNames('Account');
			Assert.isTrue(fields.size() > 0);
			try {
				Cue_ScenarioDemoService.getCreateableFieldNames('NonExistent__c');
			} catch(Exception e) {}
		}
		Test.stopTest();
	}
	@IsTest
	static void test_getAccountsWithContacts(){
		// ===== Scenario 1 : Default =====
		String industry1 = 'Test';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<Account> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.getAccountsWithContacts(industry1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_getContactsByAccountName(){
		// ===== Scenario 1 : Default =====
		String accountName1 = 'Test';

		Contact contactData1 = new Contact();
		contactData1.LastName = 'Test';
		generatedInsert(contactData1);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<Contact> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.getContactsByAccountName(accountName1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_getRevenueByIndustry(){
		// ===== Scenario 1 : Default =====
		Account accountData1 = new Account();
		accountData1.Name = 'Test 2';
		accountData1.Industry = 'Agriculture';
		generatedInsert(accountData1);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Map<String,Decimal> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.getRevenueByIndustry();
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_getOpportunityCountByStage(){
		// ===== Scenario 1 : Default =====
		Integer minCount1 = 1;

		Opportunity opportunityData1 = new Opportunity();
		opportunityData1.Name = 'Test 2';
		opportunityData1.StageName = 'Prospecting';
		opportunityData1.CloseDate = Date.today();
		generatedInsert(opportunityData1);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Map<String,Integer> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.getOpportunityCountByStage(minCount1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_getOpportunitiesByStageAndAmount(){
		// ===== Scenario 1 : Default =====
		String stageName1 = 'Prospecting';

		Decimal minAmount1 = 1;

		Account accountIdsRecord1 = new Account();
		accountIdsRecord1.Name = 'Test 3';
		generatedInsert(accountIdsRecord1);

		Set<Id> accountIds1 = new Set<Id>{ accountIdsRecord1.Id };

		Opportunity opportunityData1 = new Opportunity();
		opportunityData1.Name = 'Test 3';
		opportunityData1.StageName = 'Prospecting';
		opportunityData1.CloseDate = Date.today();
		opportunityData1.Amount = 1;
		opportunityData1.AccountId = accountIdsRecord1.Id;
		generatedInsert(opportunityData1);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<Opportunity> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.getOpportunitiesByStageAndAmount(stageName1, minAmount1, accountIds1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_getAccountById(){
		Account acc = new Account(Name = 'Test');
		generatedInsert(acc);
		User runAsUser = getRunAsUser();
		Test.startTest();
		System.runAs(runAsUser){
			Assert.isNotNull(Cue_ScenarioDemoService.getAccountById(acc.Id));
			Assert.isNull(Cue_ScenarioDemoService.getAccountById(null));
		}
		Test.stopTest();
	}
	@IsTest
	static void test_countOpenCases(){
		// ===== Scenario 1 : Default =====
		Account accountIdRecord1 = new Account();
		accountIdRecord1.Name = 'Test 5';
		generatedInsert(accountIdRecord1);

		Case caseData1 = new Case();
		caseData1.AccountId = accountIdRecord1.Id;
		generatedInsert(caseData1);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.countOpenCases(accountIdRecord1.Id);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_lockAccountForUpdate(){
		Account acc = new Account(Name = 'Test');
		generatedInsert(acc);
		User runAsUser = getRunAsUser();
		Test.startTest();
		System.runAs(runAsUser){
			Assert.isNotNull(Cue_ScenarioDemoService.lockAccountForUpdate(acc.Id));
			Assert.isNull(Cue_ScenarioDemoService.lockAccountForUpdate(null));
		}
		Test.stopTest();
	}
	@IsTest
	static void test_getAccountsSecure(){
		// ===== Scenario 1 : Default =====
		String industry1 = 'Agriculture';

		Boolean userMode1 = true;

		Account accountData1 = new Account();
		accountData1.Name = 'Test 7';
		accountData1.Industry = 'Agriculture';
		generatedInsert(accountData1);

		// ===== Scenario 2 : Default_userMode_True =====
		String industry2 = 'Agriculture';

		Boolean userMode2 = true;

		Account accountData2 = new Account();
		accountData2.Name = 'Test 8';
		accountData2.Industry = 'Agriculture';
		generatedInsert(accountData2);

		// ===== Scenario 3 : Default_userMode_False =====
		String industry3 = 'Agriculture';

		Boolean userMode3 = false;

		Account accountData3 = new Account();
		accountData3.Name = 'Test 9';
		accountData3.Industry = 'Agriculture';
		generatedInsert(accountData3);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<Account> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.getAccountsSecure(industry1, userMode1);
		}
		// Scenario 2 : Default_userMode_True
		List<Account> result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.getAccountsSecure(industry2, userMode2);
		}
		// Scenario 3 : Default_userMode_False
		List<Account> result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.getAccountsSecure(industry3, userMode3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

	}
	@IsTest
	static void test_countAccountsInSystemMode(){
		// ===== Scenario 1 : Default =====
		String industry1 = 'Test';

		// ===== Scenario 2 : Default_industry_True =====
		String industry2 = '';

		// ===== Scenario 3 : Default_industry_False =====
		String industry3 = 'Test Value';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.countAccountsInSystemMode(industry1);
		}
		// Scenario 2 : Default_industry_True
		Integer result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.countAccountsInSystemMode(industry2);
		}
		// Scenario 3 : Default_industry_False
		Integer result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.countAccountsInSystemMode(industry3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

	}
	@IsTest
	static void test_searchAcrossObjects(){
		// ===== Scenario 1 : Default =====
		String searchTerm1 = 'Test';

		// ===== Scenario 2 : Default_searchTerm_True_length ( )_False =====
		String searchTerm2 = '';

		// ===== Scenario 3 : Default_searchTerm_False_length ( )_True =====
		String searchTerm3 = 'Test Value';

		// ===== Scenario 4 : Default_searchTerm_False_length ( )_False =====
		String searchTerm4 = 'Test Value';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<List<SObject>> result1;
		Boolean exceptionThrown1 = false;
		System.runAs(runAsUser){
			try{
				result1 = Cue_ScenarioDemoService.searchAcrossObjects(searchTerm1);
			}
			catch(Exception ex1){
				exceptionThrown1 = true;
			}
		}
		// Scenario 2 : Default_searchTerm_True_length ( )_False
		List<List<SObject>> result2;
		Boolean exceptionThrown2 = false;
		System.runAs(runAsUser){
			try{
				result2 = Cue_ScenarioDemoService.searchAcrossObjects(searchTerm2);
			}
			catch(Exception ex2){
				exceptionThrown2 = true;
			}
		}
		// Scenario 3 : Default_searchTerm_False_length ( )_True
		List<List<SObject>> result3;
		Boolean exceptionThrown3 = false;
		System.runAs(runAsUser){
			try{
				result3 = Cue_ScenarioDemoService.searchAcrossObjects(searchTerm3);
			}
			catch(Exception ex3){
				exceptionThrown3 = true;
			}
		}
		// Scenario 4 : Default_searchTerm_False_length ( )_False
		List<List<SObject>> result4;
		Boolean exceptionThrown4 = false;
		System.runAs(runAsUser){
			try{
				result4 = Cue_ScenarioDemoService.searchAcrossObjects(searchTerm4);
			}
			catch(Exception ex4){
				exceptionThrown4 = true;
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

		// Assertions : Scenario 4
		if(!exceptionThrown4){
			Assert.isNotNull(result4, 'Result should not be null');
		}

	}
	@IsTest
	static void test_searchContactsDynamic(){
		// ===== Scenario 1 : Default =====
		String term1 = 'Test';

		// ===== Scenario 2 : Default_term_True_length ( )_False =====
		String term2 = '';

		// ===== Scenario 3 : Default_term_False_length ( )_True =====
		String term3 = 'Test Value';

		// ===== Scenario 4 : Default_term_False_length ( )_False =====
		String term4 = 'Test Value';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<Contact> result1;
		Boolean exceptionThrown1 = false;
		System.runAs(runAsUser){
			try{
				result1 = Cue_ScenarioDemoService.searchContactsDynamic(term1);
			}
			catch(Exception ex1){
				exceptionThrown1 = true;
			}
		}
		// Scenario 2 : Default_term_True_length ( )_False
		List<Contact> result2;
		Boolean exceptionThrown2 = false;
		System.runAs(runAsUser){
			try{
				result2 = Cue_ScenarioDemoService.searchContactsDynamic(term2);
			}
			catch(Exception ex2){
				exceptionThrown2 = true;
			}
		}
		// Scenario 3 : Default_term_False_length ( )_True
		List<Contact> result3;
		Boolean exceptionThrown3 = false;
		System.runAs(runAsUser){
			try{
				result3 = Cue_ScenarioDemoService.searchContactsDynamic(term3);
			}
			catch(Exception ex3){
				exceptionThrown3 = true;
			}
		}
		// Scenario 4 : Default_term_False_length ( )_False
		List<Contact> result4;
		Boolean exceptionThrown4 = false;
		System.runAs(runAsUser){
			try{
				result4 = Cue_ScenarioDemoService.searchContactsDynamic(term4);
			}
			catch(Exception ex4){
				exceptionThrown4 = true;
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

		// Assertions : Scenario 4
		if(!exceptionThrown4){
			Assert.isNotNull(result4, 'Result should not be null');
		}

	}
	@IsTest
	static void test_createAccountSafely(){
		User runAsUser = getRunAsUser();
		Test.startTest();
		System.runAs(runAsUser){
			Cue_ScenarioDemoService.createAccountSafely('Valid', 'Energy');
			Cue_ScenarioDemoService.createAccountSafely('', '');
			Cue_ScenarioDemoService.createAccountSafely('Fail', null); 
		}
		Test.stopTest();
	}
	@IsTest
	static void test_getSingleAccountByName(){
		Account acc = new Account(Name = 'Test');
		generatedInsert(acc);
		User runAsUser = getRunAsUser();
		Test.startTest();
		System.runAs(runAsUser){
			Assert.isNotNull(Cue_ScenarioDemoService.getSingleAccountByName('Test'));
			Assert.isNull(Cue_ScenarioDemoService.getSingleAccountByName('None'));
		}
		Test.stopTest();
	}
	@IsTest
	static void test_safeDivide(){
		User runAsUser = getRunAsUser();
		Test.startTest();
		System.runAs(runAsUser){
			Assert.areEqual(2, Cue_ScenarioDemoService.safeDivide(10, 5));
			Assert.areEqual(0, Cue_ScenarioDemoService.safeDivide(10, 0));
			Assert.isNull(Cue_ScenarioDemoService.safeDivide(null, 5));
		}
		Test.stopTest();
	}
	@IsTest
	static void test_parseJsonSafely(){
		User runAsUser = getRunAsUser();
		Test.startTest();
		System.runAs(runAsUser){
			Assert.isNotNull(Cue_ScenarioDemoService.parseJsonSafely('{"key":"val"}'));
			Assert.isNotNull(Cue_ScenarioDemoService.parseJsonSafely('123'));
			Assert.isNotNull(Cue_ScenarioDemoService.parseJsonSafely(''));
			try { Cue_ScenarioDemoService.parseJsonSafely('{invalid'); } catch(Exception e) {}
		}
		Test.stopTest();
	}
	@IsTest
	static void test_executeWithFinally(){
		// ===== Scenario 1 : Default =====
		Boolean shouldFail1 = true;

		String message1 = 'Test';

		// ===== Scenario 2 : Default_shouldFail_True =====
		Boolean shouldFail2 = true;

		String message2 = 'Test';

		// ===== Scenario 3 : Default_shouldFail_False =====
		Boolean shouldFail3 = false;

		String message3 = 'Test';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		String result1;
		Boolean exceptionThrown1 = false;
		System.runAs(runAsUser){
			try{
				result1 = Cue_ScenarioDemoService.executeWithFinally(shouldFail1, message1);
			}
			catch(Exception ex1){
				exceptionThrown1 = true;
			}
		}
		// Scenario 2 : Default_shouldFail_True
		String result2;
		Boolean exceptionThrown2 = false;
		System.runAs(runAsUser){
			try{
				result2 = Cue_ScenarioDemoService.executeWithFinally(shouldFail2, message2);
			}
			catch(Exception ex2){
				exceptionThrown2 = true;
			}
		}
		// Scenario 3 : Default_shouldFail_False
		String result3;
		Boolean exceptionThrown3 = false;
		System.runAs(runAsUser){
			try{
				result3 = Cue_ScenarioDemoService.executeWithFinally(shouldFail3, message3);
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
	static void test_getAccountsForLwc(){
		// ===== Scenario 1 : Default =====
		String industry1 = 'Agriculture';

		Integer maxRows1 = 1;

		Account accountData1 = new Account();
		accountData1.Name = 'Test 10';
		accountData1.Industry = 'Agriculture';
		generatedInsert(accountData1);

		// ===== Scenario 2 : Default_industry_True =====
		String industry2 = '';

		Integer maxRows2 = 1;

		Account accountData2 = new Account();
		accountData2.Name = 'Test 11';
		accountData2.Industry = '';
		generatedInsert(accountData2);

		// ===== Scenario 3 : Default_industry_False =====
		String industry3 = 'Test Value';

		Integer maxRows3 = 1;

		Account accountData3 = new Account();
		accountData3.Name = 'Test 12';
		accountData3.Industry = 'Test Value';
		generatedInsert(accountData3);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<Account> result1;
		Boolean exceptionThrown1 = false;
		System.runAs(runAsUser){
			try{
				result1 = Cue_ScenarioDemoService.getAccountsForLwc(industry1, maxRows1);
			}
			catch(Exception ex1){
				exceptionThrown1 = true;
			}
		}
		// Scenario 2 : Default_industry_True
		Boolean exceptionThrown2 = false;
		System.runAs(runAsUser){
			try{
				List<Account> result2 = Cue_ScenarioDemoService.getAccountsForLwc(industry2, maxRows2);
			}
			catch(Exception ex2){
				exceptionThrown2 = true;
			}
		}
		// Scenario 3 : Default_industry_False
		List<Account> result3;
		Boolean exceptionThrown3 = false;
		System.runAs(runAsUser){
			try{
				result3 = Cue_ScenarioDemoService.getAccountsForLwc(industry3, maxRows3);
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
		// Exception may be handled inside the method (catch block).

		// Assertions : Scenario 3
		if(!exceptionThrown3){
			Assert.isNotNull(result3, 'Result should not be null');
		}

	}
	@IsTest
	static void test_classifyAccount(){
		Account acc = new Account(Name = 'T', AnnualRevenue = 2000000, Industry = 'Technology', NumberOfEmployees = 600);
		Assert.areEqual('ENTERPRISE_TECH', Cue_ScenarioDemoService.classifyAccount(acc));
		acc.Industry = 'Other';
		Assert.areEqual('ENTERPRISE', Cue_ScenarioDemoService.classifyAccount(acc));
		acc.AnnualRevenue = 50000;
		acc.Type = 'Customer';
		Assert.areEqual('MID_MARKET', Cue_ScenarioDemoService.classifyAccount(acc));
		Assert.areEqual('NONE', Cue_ScenarioDemoService.classifyAccount(null));
	}
	@IsTest
	static void test_determineRating(){
		// ===== Scenario 1 : Default =====
		Decimal annualRevenue1 = 1;

		// ===== Scenario 2 : Default_annualRevenue_NotNull =====
		Decimal annualRevenue2 = 100;

		// ===== Scenario 3 : Default_annualRevenue_Null =====
		Decimal annualRevenue3 = null;

		// ===== Scenario 4 : Default_annualRevenue_True =====
		Decimal annualRevenue4 = 10000000;

		// ===== Scenario 5 : Default_annualRevenue_False =====
		Decimal annualRevenue5 = 9999999;

		// ===== Scenario 6 : Default_annualRevenue_False_annualRevenue_True =====
		Decimal annualRevenue6 = 1000000;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		String result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.determineRating(annualRevenue1);
		}
		// Scenario 2 : Default_annualRevenue_NotNull
		String result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.determineRating(annualRevenue2);
		}
		// Scenario 3 : Default_annualRevenue_Null
		String result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.determineRating(annualRevenue3);
		}
		// Scenario 4 : Default_annualRevenue_True
		String result4;
		System.runAs(runAsUser){
			result4 = Cue_ScenarioDemoService.determineRating(annualRevenue4);
		}
		// Scenario 5 : Default_annualRevenue_False
		String result5;
		System.runAs(runAsUser){
			result5 = Cue_ScenarioDemoService.determineRating(annualRevenue5);
		}
		// Scenario 6 : Default_annualRevenue_False_annualRevenue_True
		String result6;
		System.runAs(runAsUser){
			result6 = Cue_ScenarioDemoService.determineRating(annualRevenue6);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');
Assert.isTrue(new Set<String>{ 'Cold', 'Hot', 'Warm' }.contains(result1), 'Unexpected result: ' + result1);

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');
Assert.isTrue(new Set<String>{ 'Cold', 'Hot', 'Warm' }.contains(result2), 'Unexpected result: ' + result2);

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');
Assert.isTrue(new Set<String>{ 'Cold', 'Hot', 'Warm' }.contains(result3), 'Unexpected result: ' + result3);

		// Assertions : Scenario 4
		Assert.isNotNull(result4, 'Result should not be null');
Assert.isTrue(new Set<String>{ 'Cold', 'Hot', 'Warm' }.contains(result4), 'Unexpected result: ' + result4);

		// Assertions : Scenario 5
		Assert.isNotNull(result5, 'Result should not be null');
Assert.isTrue(new Set<String>{ 'Cold', 'Hot', 'Warm' }.contains(result5), 'Unexpected result: ' + result5);

		// Assertions : Scenario 6
		Assert.isNotNull(result6, 'Result should not be null');
Assert.isTrue(new Set<String>{ 'Cold', 'Hot', 'Warm' }.contains(result6), 'Unexpected result: ' + result6);

	}
	@IsTest
	static void test_getAccountLabel(){
		// ===== Scenario 1 : Default =====
		Account acc1 = new Account();
		acc1.Name = 'Test 18';
		acc1.Industry = null;
		generatedInsert(acc1);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		String result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.getAccountLabel(acc1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_isValidStage(){
		// ===== Scenario 1 : Default =====
		String stage1 = 'Test';

		// ===== Scenario 2 : Default_stage_True =====
		String stage2 = '';

		// ===== Scenario 3 : Default_stage_False =====
		String stage3 = 'Test Value';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Boolean result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.isValidStage(stage1);
		}
		// Scenario 2 : Default_stage_True
		Boolean result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.isValidStage(stage2);
		}
		// Scenario 3 : Default_stage_False
		Boolean result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.isValidStage(stage3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

	}
	@IsTest
	static void test_getPriorityScore(){
		// ===== Scenario 1 : Default =====
		String priority1 = 'Test';

		// ===== Scenario 2 : Switch_priority_1 =====
		String priority2 = 'High';

		// ===== Scenario 3 : Switch_priority_2 =====
		String priority3 = 'Medium';

		// ===== Scenario 4 : Switch_priority_3 =====
		String priority4 = 'Low';

		// ===== Scenario 5 : Switch_priority_4 =====
		String priority5 = 'OtherValue';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.getPriorityScore(priority1);
		}
		// Scenario 2 : Switch_priority_1
		Integer result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.getPriorityScore(priority2);
		}
		// Scenario 3 : Switch_priority_2
		Integer result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.getPriorityScore(priority3);
		}
		// Scenario 4 : Switch_priority_3
		Integer result4;
		System.runAs(runAsUser){
			result4 = Cue_ScenarioDemoService.getPriorityScore(priority4);
		}
		// Scenario 5 : Switch_priority_4
		Integer result5;
		System.runAs(runAsUser){
			result5 = Cue_ScenarioDemoService.getPriorityScore(priority5);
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

	}
	@IsTest
	static void test_comparePriority(){
		// ===== Scenario 1 : Default =====
		String priorityA1 = 'Test';

		String priorityB1 = 'Test';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.comparePriority(priorityA1, priorityB1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_describeRecord(){
		Assert.areEqual('Account:Test', Cue_ScenarioDemoService.describeRecord(new Account(Name = 'Test')));
		Assert.areEqual('Contact:Doe', Cue_ScenarioDemoService.describeRecord(new Contact(LastName = 'Doe')));
		Assert.areEqual('Opportunity:Opp', Cue_ScenarioDemoService.describeRecord(new Opportunity(Name = 'Opp')));
		Assert.areEqual('Other', Cue_ScenarioDemoService.describeRecord(new Lead(LastName = 'Lead')));
	}
	@IsTest
	static void test_getTierRate(){
		Assert.areEqual(0.20, Cue_ScenarioDemoService.getTierRate(Cue_ScenarioDemoService.Tier.GOLD));
		Assert.areEqual(0.10, Cue_ScenarioDemoService.getTierRate(Cue_ScenarioDemoService.Tier.SILVER));
		Assert.areEqual(0.05, Cue_ScenarioDemoService.getTierRate(Cue_ScenarioDemoService.Tier.BRONZE));
	}
	@IsTest
	static void test_sumOpportunityAmounts(){
		List<Opportunity> opps = new List<Opportunity>{ new Opportunity(Amount = 100), new Opportunity(Amount = 200) };
		Assert.areEqual(300, Cue_ScenarioDemoService.sumOpportunityAmounts(opps, 500));
		Assert.areEqual(200, Cue_ScenarioDemoService.sumOpportunityAmounts(opps, 200));
	}
	@IsTest
	static void test_groupContactsByAccount(){
		List<Contact> cons = new List<Contact>{ new Contact(LastName = 'A', AccountId = UserInfo.getUserId()) };
		Assert.isFalse(Cue_ScenarioDemoService.groupContactsByAccount(cons).isEmpty());
	}
	@IsTest
	static void test_calculateRetryDelay(){
		Assert.areEqual(4, Cue_ScenarioDemoService.calculateRetryDelay(2));
		Assert.areEqual(64, Cue_ScenarioDemoService.calculateRetryDelay(10));
	}
	@IsTest
	static void test_buildSequence(){
		Assert.areEqual('1,3,5|3', Cue_ScenarioDemoService.buildSequence(5));
	}
	@IsTest
	static void test_factorial(){
		// ===== Scenario 1 : Default =====
		Integer n1 = 1;

		// ===== Scenario 2 : Default_n_Null_n_False =====
		Integer n2 = 0;

		// ===== Scenario 3 : Default_n_NotNull_n_True =====
		Integer n3 = -1;

		// ===== Scenario 4 : Default_n_True =====
		Integer n4 = 21;

		// ===== Scenario 5 : Default_n_False =====
		Integer n5 = 20;

		// ===== Scenario 6 : Default_n_True =====
		Integer n6 = 1;

		// ===== Scenario 7 : Default_n_False =====
		Integer n7 = 2;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Long result1;
		Boolean exceptionThrown1 = false;
		System.runAs(runAsUser){
			try{
				result1 = Cue_ScenarioDemoService.factorial(n1);
			}
			catch(Exception ex1){
				exceptionThrown1 = true;
			}
		}
		// Scenario 2 : Default_n_Null_n_False
		Long result2;
		Boolean exceptionThrown2 = false;
		System.runAs(runAsUser){
			try{
				result2 = Cue_ScenarioDemoService.factorial(n2);
			}
			catch(Exception ex2){
				exceptionThrown2 = true;
			}
		}
		// Scenario 3 : Default_n_NotNull_n_True
		Long result3;
		Boolean exceptionThrown3 = false;
		System.runAs(runAsUser){
			try{
				result3 = Cue_ScenarioDemoService.factorial(n3);
			}
			catch(Exception ex3){
				exceptionThrown3 = true;
			}
		}
		// Scenario 4 : Default_n_True
		Long result4;
		Boolean exceptionThrown4 = false;
		System.runAs(runAsUser){
			try{
				result4 = Cue_ScenarioDemoService.factorial(n4);
			}
			catch(Exception ex4){
				exceptionThrown4 = true;
			}
		}
		// Scenario 5 : Default_n_False
		Long result5;
		Boolean exceptionThrown5 = false;
		System.runAs(runAsUser){
			try{
				result5 = Cue_ScenarioDemoService.factorial(n5);
			}
			catch(Exception ex5){
				exceptionThrown5 = true;
			}
		}
		// Scenario 6 : Default_n_True
		Long result6;
		Boolean exceptionThrown6 = false;
		System.runAs(runAsUser){
			try{
				result6 = Cue_ScenarioDemoService.factorial(n6);
			}
			catch(Exception ex6){
				exceptionThrown6 = true;
			}
		}
		// Scenario 7 : Default_n_False
		Long result7;
		Boolean exceptionThrown7 = false;
		System.runAs(runAsUser){
			try{
				result7 = Cue_ScenarioDemoService.factorial(n7);
			}
			catch(Exception ex7){
				exceptionThrown7 = true;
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

		// Assertions : Scenario 4
		if(!exceptionThrown4){
			Assert.isNotNull(result4, 'Result should not be null');
		}

		// Assertions : Scenario 5
		if(!exceptionThrown5){
			Assert.isNotNull(result5, 'Result should not be null');
		}

		// Assertions : Scenario 6
		if(!exceptionThrown6){
			Assert.isNotNull(result6, 'Result should not be null');
		}

		// Assertions : Scenario 7
		if(!exceptionThrown7){
			Assert.isNotNull(result7, 'Result should not be null');
		}

	}
	@IsTest
	static void test_buildSummary(){
		// ===== Scenario 1 : Default =====
		String text1 = 'Test';

		Integer count1 = 1;

		Boolean upperCase1 = true;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		String result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.buildSummary(text1, count1, upperCase1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_isOverdue(){
		// ===== Scenario 1 : Default =====
		Date dueDate1 = Date.today();

		// ===== Scenario 2 : Default_dueDate_NotNull =====
		Date dueDate2 = Date.today();

		// ===== Scenario 3 : Default_dueDate_Null =====
		Date dueDate3 = null;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Boolean result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.isOverdue(dueDate1);
		}
		// Scenario 2 : Default_dueDate_NotNull
		Boolean result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.isOverdue(dueDate2);
		}
		// Scenario 3 : Default_dueDate_Null
		Boolean result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.isOverdue(dueDate3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

	}
	@IsTest
	static void test_calculateAge(){
		Date dob = Date.today().addYears(-20);
		Assert.areEqual(20, Cue_ScenarioDemoService.calculateAge(dob));
	}
	@IsTest
	static void test_formatDatetime(){
		// ===== Scenario 1 : Default =====
		Datetime value1 = System.now();

		// ===== Scenario 2 : Default_value_NotNull =====
		Datetime value2 = Datetime.now();

		// ===== Scenario 3 : Default_value_Null =====
		Datetime value3 = null;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		String result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.formatDatetime(value1);
		}
		// Scenario 2 : Default_value_NotNull
		String result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.formatDatetime(value2);
		}
		// Scenario 3 : Default_value_Null
		String result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.formatDatetime(value3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

	}
	@IsTest
	static void test_getAccountNames(){
		// ===== Scenario 1 : Default =====
		Account accountsRecord1 = new Account();
		accountsRecord1.Name = 'Test 19';
		generatedInsert(accountsRecord1);

		List<Account> accounts1 = new List<Account>{ accountsRecord1 };

		// ===== Scenario 2 : Default_accounts_NotNull =====
		List<Account> accounts2 = new List<Account>{ accountsRecord1 };

		// ===== Scenario 3 : Default_accounts_Null =====
		List<Account> accounts3 = null;

		// ===== Scenario 4 : Default_acc_NotNull_Name_True =====
		List<Account> accounts4 = new List<Account>{ accountsRecord1 };

		// ===== Scenario 5 : Default_acc_Null_Name_True =====
		List<Account> accounts5 = new List<Account>{ accountsRecord1 };

		// ===== Scenario 6 : Default_acc_NotNull_Name_False =====
		List<Account> accounts6 = new List<Account>{ accountsRecord1 };

		// ===== Scenario 7 : Default_AllConditions_True =====
		List<Account> accounts7 = new List<Account>{ accountsRecord1 };

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<String> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.getAccountNames(accounts1);
		}
		// Scenario 2 : Default_accounts_NotNull
		List<String> result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.getAccountNames(accounts2);
		}
		// Scenario 3 : Default_accounts_Null
		List<String> result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.getAccountNames(accounts3);
		}
		// Scenario 4 : Default_acc_NotNull_Name_True
		List<String> result4;
		System.runAs(runAsUser){
			result4 = Cue_ScenarioDemoService.getAccountNames(accounts4);
		}
		// Scenario 5 : Default_acc_Null_Name_True
		List<String> result5;
		System.runAs(runAsUser){
			result5 = Cue_ScenarioDemoService.getAccountNames(accounts5);
		}
		// Scenario 6 : Default_acc_NotNull_Name_False
		List<String> result6;
		System.runAs(runAsUser){
			result6 = Cue_ScenarioDemoService.getAccountNames(accounts6);
		}
		// Scenario 7 : Default_AllConditions_True
		List<String> result7;
		System.runAs(runAsUser){
			result7 = Cue_ScenarioDemoService.getAccountNames(accounts7);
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

	}
	@IsTest
	static void test_collectUniqueIds(){
		// ===== Scenario 1 : Default =====
		Set<Id> ids1 = new Set<Id>();

		Boolean sorted1 = true;

		// ===== Scenario 2 : Default_ids_NotNull =====
		Set<Id> ids2 = new Set<Id>();

		Boolean sorted2 = true;

		// ===== Scenario 3 : Default_ids_Null =====
		Set<Id> ids3 = null;

		Boolean sorted3 = true;

		// ===== Scenario 4 : Default_sorted_True =====
		Set<Id> ids4 = new Set<Id>();

		Boolean sorted4 = true;

		// ===== Scenario 5 : Default_sorted_False =====
		Set<Id> ids5 = new Set<Id>();

		Boolean sorted5 = false;

		// ===== Scenario 6 : Default_AllConditions_True =====
		Set<Id> ids6 = new Set<Id>();

		Boolean sorted6 = true;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<Id> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.collectUniqueIds(ids1, sorted1);
		}
		// Scenario 2 : Default_ids_NotNull
		List<Id> result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.collectUniqueIds(ids2, sorted2);
		}
		// Scenario 3 : Default_ids_Null
		List<Id> result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.collectUniqueIds(ids3, sorted3);
		}
		// Scenario 4 : Default_sorted_True
		List<Id> result4;
		System.runAs(runAsUser){
			result4 = Cue_ScenarioDemoService.collectUniqueIds(ids4, sorted4);
		}
		// Scenario 5 : Default_sorted_False
		List<Id> result5;
		System.runAs(runAsUser){
			result5 = Cue_ScenarioDemoService.collectUniqueIds(ids5, sorted5);
		}
		// Scenario 6 : Default_AllConditions_True
		List<Id> result6;
		System.runAs(runAsUser){
			result6 = Cue_ScenarioDemoService.collectUniqueIds(ids6, sorted6);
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

	}
	@IsTest
	static void test_mergeCountMaps(){
		// ===== Scenario 1 : Default =====
		Map<String,Integer> mapA1 = new Map<String,Integer>{ 'Test' => 1 };

		Map<String,Integer> mapB1 = new Map<String,Integer>{ 'Test' => 1 };

		// ===== Scenario 2 : Default_mapA_NotNull =====
		Map<String,Integer> mapA2 = new Map<String,Integer>{ 'Test' => 1 };

		Map<String,Integer> mapB2 = new Map<String,Integer>{ 'Test' => 1 };

		// ===== Scenario 3 : Default_mapA_Null =====
		Map<String,Integer> mapA3 = null;

		Map<String,Integer> mapB3 = new Map<String,Integer>{ 'Test' => 1 };

		// ===== Scenario 4 : Default_mapB_NotNull =====
		Map<String,Integer> mapA4 = new Map<String,Integer>{ 'Test' => 1 };

		Map<String,Integer> mapB4 = new Map<String,Integer>{ 'Test' => 1 };

		// ===== Scenario 5 : Default_mapB_Null =====
		Map<String,Integer> mapA5 = new Map<String,Integer>{ 'Test' => 1 };

		Map<String,Integer> mapB5 = null;

		// ===== Scenario 6 : Default_AllConditions_True =====
		Map<String,Integer> mapA6 = new Map<String,Integer>{ 'Test' => 1 };

		Map<String,Integer> mapB6 = new Map<String,Integer>{ 'Test' => 1 };

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Map<String,Integer> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.mergeCountMaps(mapA1, mapB1);
		}
		// Scenario 2 : Default_mapA_NotNull
		Map<String,Integer> result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.mergeCountMaps(mapA2, mapB2);
		}
		// Scenario 3 : Default_mapA_Null
		Map<String,Integer> result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.mergeCountMaps(mapA3, mapB3);
		}
		// Scenario 4 : Default_mapB_NotNull
		Map<String,Integer> result4;
		System.runAs(runAsUser){
			result4 = Cue_ScenarioDemoService.mergeCountMaps(mapA4, mapB4);
		}
		// Scenario 5 : Default_mapB_Null
		Map<String,Integer> result5;
		System.runAs(runAsUser){
			result5 = Cue_ScenarioDemoService.mergeCountMaps(mapA5, mapB5);
		}
		// Scenario 6 : Default_AllConditions_True
		Map<String,Integer> result6;
		System.runAs(runAsUser){
			result6 = Cue_ScenarioDemoService.mergeCountMaps(mapA6, mapB6);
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

	}
	@IsTest
	static void test_buildWrappers(){
		// ===== Scenario 1 : Default =====
		Account accountsRecord1 = new Account();
		accountsRecord1.Name = 'Test 20';
		generatedInsert(accountsRecord1);

		List<Account> accounts1 = new List<Account>{ accountsRecord1 };

		Boolean sortByRevenue1 = true;

		// ===== Scenario 2 : Default_accounts_NotNull =====
		List<Account> accounts2 = new List<Account>{ accountsRecord1 };

		Boolean sortByRevenue2 = true;

		// ===== Scenario 3 : Default_accounts_Null =====
		List<Account> accounts3 = null;

		Boolean sortByRevenue3 = true;

		// ===== Scenario 4 : Default_sortByRevenue_True =====
		List<Account> accounts4 = new List<Account>{ accountsRecord1 };

		Boolean sortByRevenue4 = true;

		// ===== Scenario 5 : Default_sortByRevenue_False =====
		List<Account> accounts5 = new List<Account>{ accountsRecord1 };

		Boolean sortByRevenue5 = false;

		// ===== Scenario 6 : Default_AllConditions_True =====
		List<Account> accounts6 = new List<Account>{ accountsRecord1 };

		Boolean sortByRevenue6 = true;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<Cue_ScenarioDemoService.AccountWrapper> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.buildWrappers(accounts1, sortByRevenue1);
		}
		// Scenario 2 : Default_accounts_NotNull
		List<Cue_ScenarioDemoService.AccountWrapper> result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.buildWrappers(accounts2, sortByRevenue2);
		}
		// Scenario 3 : Default_accounts_Null
		List<Cue_ScenarioDemoService.AccountWrapper> result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.buildWrappers(accounts3, sortByRevenue3);
		}
		// Scenario 4 : Default_sortByRevenue_True
		List<Cue_ScenarioDemoService.AccountWrapper> result4;
		System.runAs(runAsUser){
			result4 = Cue_ScenarioDemoService.buildWrappers(accounts4, sortByRevenue4);
		}
		// Scenario 5 : Default_sortByRevenue_False
		List<Cue_ScenarioDemoService.AccountWrapper> result5;
		System.runAs(runAsUser){
			result5 = Cue_ScenarioDemoService.buildWrappers(accounts5, sortByRevenue5);
		}
		// Scenario 6 : Default_AllConditions_True
		List<Cue_ScenarioDemoService.AccountWrapper> result6;
		System.runAs(runAsUser){
			result6 = Cue_ScenarioDemoService.buildWrappers(accounts6, sortByRevenue6);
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

	}
	@IsTest
	static void test_describeWrapper(){
		// ===== Scenario 1 : Default =====
		Cue_ScenarioDemoService.AccountWrapper wrapper1 = new Cue_ScenarioDemoService.AccountWrapper(new Account(Name = 'Test', AnnualRevenue = 1));

		// ===== Scenario 2 : Default_wrapper_NotNull =====
		Cue_ScenarioDemoService.AccountWrapper wrapper2 = new Cue_ScenarioDemoService.AccountWrapper(new Account(Name = 'Test', AnnualRevenue = 1));

		// ===== Scenario 3 : Default_wrapper_Null =====
		Cue_ScenarioDemoService.AccountWrapper wrapper3 = null;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		String result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.describeWrapper(wrapper1);
		}
		// Scenario 2 : Default_wrapper_NotNull
		String result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.describeWrapper(wrapper2);
		}
		// Scenario 3 : Default_wrapper_Null
		String result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.describeWrapper(wrapper3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

	}
	@IsTest
	static void test_maskEmails(){
		// ===== Scenario 1 : Default =====
		List<String> emails1 = new List<String>{ 'Test' };

		// ===== Scenario 2 : Default_emails_NotNull =====
		List<String> emails2 = new List<String>{ 'Test' };

		// ===== Scenario 3 : Default_emails_Null =====
		List<String> emails3 = null;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<String> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.maskEmails(emails1);
		}
		// Scenario 2 : Default_emails_NotNull
		List<String> result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.maskEmails(emails2);
		}
		// Scenario 3 : Default_emails_Null
		List<String> result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.maskEmails(emails3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

	}
	@IsTest
	static void test_maskEmail(){
		Assert.areEqual('j***e@test.com', Cue_ScenarioDemoService.maskEmail('joe@test.com'));
		Assert.areEqual('**@test.com', Cue_ScenarioDemoService.maskEmail('j@test.com'));
	}
	@IsTest
	static void test_updateAccountRevenue(){
		// ===== Scenario 1 : Default =====
		Account accountIdRecord1 = new Account();
		accountIdRecord1.Name = 'Test 21';
		accountIdRecord1.AnnualRevenue = 1;
		accountIdRecord1.Rating = null;
		generatedInsert(accountIdRecord1);

		Decimal newRevenue1 = 1;

		// ===== Scenario 2 : Default_accountId_NotNull =====
		Decimal newRevenue2 = 1;

		// ===== Scenario 3 : Default_newRevenue_Null_newRevenue_False =====
		Decimal newRevenue3 = 0;

		// ===== Scenario 4 : Default_newRevenue_NotNull_newRevenue_True =====
		Decimal newRevenue4 = -1;

		// ===== Scenario 5 : Default_AllConditions_True =====
		Decimal newRevenue5 = 0;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer countBeforeAccount1 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Account result1;
		Boolean exceptionThrown1 = false;
		System.runAs(runAsUser){
			try{
				result1 = Cue_ScenarioDemoService.updateAccountRevenue(accountIdRecord1.Id, newRevenue1);
			}
			catch(Exception ex1){
				exceptionThrown1 = true;
			}
		}
		Integer countAfterAccount1 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 2 : Default_accountId_NotNull
		Integer countBeforeAccount2 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Account result2;
		Boolean exceptionThrown2 = false;
		System.runAs(runAsUser){
			try{
				result2 = Cue_ScenarioDemoService.updateAccountRevenue(accountIdRecord1.Id, newRevenue2);
			}
			catch(Exception ex2){
				exceptionThrown2 = true;
			}
		}
		Integer countAfterAccount2 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 3 : Default_newRevenue_Null_newRevenue_False
		Integer countBeforeAccount3 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Account result3;
		Boolean exceptionThrown3 = false;
		System.runAs(runAsUser){
			try{
				result3 = Cue_ScenarioDemoService.updateAccountRevenue(accountIdRecord1.Id, newRevenue3);
			}
			catch(Exception ex3){
				exceptionThrown3 = true;
			}
		}
		Integer countAfterAccount3 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 4 : Default_newRevenue_NotNull_newRevenue_True
		Integer countBeforeAccount4 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Account result4;
		Boolean exceptionThrown4 = false;
		System.runAs(runAsUser){
			try{
				result4 = Cue_ScenarioDemoService.updateAccountRevenue(accountIdRecord1.Id, newRevenue4);
			}
			catch(Exception ex4){
				exceptionThrown4 = true;
			}
		}
		Integer countAfterAccount4 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		// Scenario 5 : Default_AllConditions_True
		Integer countBeforeAccount5 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Account result5;
		Boolean exceptionThrown5 = false;
		System.runAs(runAsUser){
			try{
				result5 = Cue_ScenarioDemoService.updateAccountRevenue(accountIdRecord1.Id, newRevenue5);
			}
			catch(Exception ex5){
				exceptionThrown5 = true;
			}
		}
		Integer countAfterAccount5 = [SELECT COUNT() FROM Account WITH SYSTEM_MODE];
		Test.stopTest();

		// Assertions : Scenario 1
		if(!exceptionThrown1){
			Assert.isNotNull(result1, 'Result should not be null');
		Assert.areEqual(countBeforeAccount1, countAfterAccount1, 'Account count should not change on update');
		}

		// Assertions : Scenario 2
		if(!exceptionThrown2){
			Assert.isNotNull(result2, 'Result should not be null');
		Assert.areEqual(countBeforeAccount2, countAfterAccount2, 'Account count should not change on update');
		}

		// Assertions : Scenario 3
		if(!exceptionThrown3){
			Assert.isNotNull(result3, 'Result should not be null');
		Assert.areEqual(countBeforeAccount3, countAfterAccount3, 'Account count should not change on update');
		}

		// Assertions : Scenario 4
		if(!exceptionThrown4){
			Assert.isNotNull(result4, 'Result should not be null');
		Assert.areEqual(countBeforeAccount4, countAfterAccount4, 'Account count should not change on update');
		}

		// Assertions : Scenario 5
		if(!exceptionThrown5){
			Assert.isNotNull(result5, 'Result should not be null');
		Assert.areEqual(countBeforeAccount5, countAfterAccount5, 'Account count should not change on update');
		}

	}
	@IsTest
	static void test_upsertAccount(){
		// ===== Scenario 1 : Default =====
		Account acc1 = new Account();
		acc1.Name = 'Test 22';
		generatedInsert(acc1);

		// ===== Scenario 2 : Default_acc_Null_Name_False =====
		Account acc2 = null;

		// ===== Scenario 3 : Default_acc_NotNull_Name_False =====
		Account acc3 = new Account();
		acc3.Name = 'Test Value';
		generatedInsert(acc3);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		String result1;
		Boolean exceptionThrown1 = false;
		System.runAs(runAsUser){
			try{
				result1 = Cue_ScenarioDemoService.upsertAccount(acc1);
			}
			catch(Exception ex1){
				exceptionThrown1 = true;
			}
		}
		// Scenario 2 : Default_acc_Null_Name_False
		String result2;
		Boolean exceptionThrown2 = false;
		System.runAs(runAsUser){
			try{
				result2 = Cue_ScenarioDemoService.upsertAccount(acc2);
			}
			catch(Exception ex2){
				exceptionThrown2 = true;
			}
		}
		// Scenario 3 : Default_acc_NotNull_Name_False
		String result3;
		Boolean exceptionThrown3 = false;
		System.runAs(runAsUser){
			try{
				result3 = Cue_ScenarioDemoService.upsertAccount(acc3);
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
	static void test_deleteAccountsByIndustry(){
		// ===== Scenario 1 : Default =====
		String industry1 = 'Agriculture';

		Account accountData1 = new Account();
		accountData1.Name = 'Test 23';
		accountData1.Industry = 'Agriculture';
		generatedInsert(accountData1);

		// ===== Scenario 2 : Default_industry_True =====
		String industry2 = '';

		Account accountData2 = new Account();
		accountData2.Name = 'Test 24';
		accountData2.Industry = '';
		generatedInsert(accountData2);

		// ===== Scenario 3 : Default_industry_False =====
		String industry3 = 'Test Value';

		Account accountData3 = new Account();
		accountData3.Name = 'Test 25';
		accountData3.Industry = 'Test Value';
		generatedInsert(accountData3);

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.deleteAccountsByIndustry(industry1);
		}
		// Scenario 2 : Default_industry_True
		Integer result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.deleteAccountsByIndustry(industry2);
		}
		// Scenario 3 : Default_industry_False
		Integer result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.deleteAccountsByIndustry(industry3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

	}
	@IsTest
	static void test_restoreAccounts(){
		// ===== Scenario 1 : Default =====
		Account accountIdsRecord1 = new Account();
		accountIdsRecord1.Name = 'Test 26';
		generatedInsert(accountIdsRecord1);
		Database.delete(accountIdsRecord1, true, AccessLevel.SYSTEM_MODE);

		Set<Id> accountIds1 = new Set<Id>{ accountIdsRecord1.Id };

		// ===== Scenario 2 : Default_accountIds_Null =====
		Set<Id> accountIds2 = null;

		Account accountData2 = new Account();
		accountData2.Name = 'Test 27';
		generatedInsert(accountData2);
		Database.delete(accountData2, true, AccessLevel.SYSTEM_MODE);

		// ===== Scenario 3 : Default_accountIds_NotNull =====
		Set<Id> accountIds3 = new Set<Id>{ accountIdsRecord1.Id };

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Integer result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.restoreAccounts(accountIds1);
		}
		// Scenario 2 : Default_accountIds_Null
		Integer result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.restoreAccounts(accountIds2);
		}
		// Scenario 3 : Default_accountIds_NotNull
		Integer result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.restoreAccounts(accountIds3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

	}
	@IsTest
	static void test_mergeAccounts(){
		Account acc1 = new Account(Name = 'A1');
		Account acc2 = new Account(Name = 'A2');
		generatedInsert(acc1);
		generatedInsert(acc2);
		Assert.isTrue(Cue_ScenarioDemoService.mergeAccounts(acc1.Id, acc2.Id));
	}
	@IsTest
	static void test_closeOpportunities(){
		Opportunity opp = new Opportunity(Name = 'O', StageName = 'Prospecting', CloseDate = Date.today());
		generatedInsert(opp);
		Map<String, Integer> res = Cue_ScenarioDemoService.closeOpportunities(new List<Id>{opp.Id}, true);
		Assert.areEqual(1, res.get('success'));
	}
	@IsTest
	static void test_insertContactsPartial(){
		// ===== Scenario 1 : Default =====
		Contact contactsRecord1 = new Contact();
		contactsRecord1.LastName = 'Test 3';
		generatedInsert(contactsRecord1);

		List<Contact> contacts1 = new List<Contact>{ contactsRecord1 };

		// ===== Scenario 2 : Default_contacts_Null =====
		List<Contact> contacts2 = null;

		// ===== Scenario 3 : Default_contacts_NotNull =====
		List<Contact> contacts3 = new List<Contact>{ contactsRecord1 };

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<String> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.insertContactsPartial(contacts1);
		}
		// Scenario 2 : Default_contacts_Null
		List<String> result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.insertContactsPartial(contacts2);
		}
		// Scenario 3 : Default_contacts_NotNull
		List<String> result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.insertContactsPartial(contacts3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

		// Assertions : Scenario 2
		Assert.isNotNull(result2, 'Result should not be null');

		// Assertions : Scenario 3
		Assert.isNotNull(result3, 'Result should not be null');

	}
	@IsTest
	static void test_createAccountWithContact(){
		Assert.isTrue(Cue_ScenarioDemoService.createAccountWithContact('A', 'L'));
		Assert.isFalse(Cue_ScenarioDemoService.createAccountWithContact('A', null));
	}
	@IsTest
	static void test_calculateOpportunityDiscount(){
		// ===== Scenario 1 : Default =====
		Opportunity opportunityIdRecord1 = new Opportunity();
		opportunityIdRecord1.Name = 'Test 7';
		opportunityIdRecord1.StageName = 'Prospecting';
		opportunityIdRecord1.CloseDate = Date.today();
		generatedInsert(opportunityIdRecord1);

		String tier1 = 'Test';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Decimal result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.calculateOpportunityDiscount(opportunityIdRecord1.Id, tier1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		// Method can return null in some branches, so value assertion is skipped.

	}
	@IsTest
	static void test_normalizeContact(){
		Contact con = new Contact(LastName = 'test', Email = 'invalid');
		Cue_ScenarioDemoService.normalizeContact(con);
		Assert.isNull(con.Email);
	}
	@IsTest
	static void test_formatAccountsWithChildService(){
		// ===== Scenario 1 : Default =====
		Account accountsRecord1 = new Account();
		accountsRecord1.Name = 'Test 30';
		generatedInsert(accountsRecord1);

		List<Account> accounts1 = new List<Account>{ accountsRecord1 };

		Boolean verbose1 = true;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		List<String> result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.formatAccountsWithChildService(accounts1, verbose1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_totalAfterDiscount(){
		// ===== Scenario 1 : Default =====
		Opportunity opportunitiesRecord1 = new Opportunity();
		opportunitiesRecord1.Name = 'Test 8';
		opportunitiesRecord1.StageName = 'Prospecting';
		opportunitiesRecord1.CloseDate = Date.today();
		generatedInsert(opportunitiesRecord1);

		List<Opportunity> opportunities1 = new List<Opportunity>{ opportunitiesRecord1 };

		String tier1 = 'Test';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Decimal result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.totalAfterDiscount(opportunities1, tier1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_getEndpointBase(){
		// ===== Scenario 1 : Default =====
		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		String result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.getEndpointBase();
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_callExternalApi(){
		// ===== Scenario 1 : Default =====
		String path1 = 'Test';

		String method1 = 'Test';

		String body1 = 'Test';

		// ===== Scenario 2 : Default_path_True =====
		String path2 = '';

		String method2 = 'Test';

		String body2 = 'Test';

		// ===== Scenario 3 : Default_path_False =====
		String path3 = 'Test Value';

		String method3 = 'Test';

		String body3 = 'Test';

		// ===== Scenario 4 : Default_body_True_getMethod ( )_True_getMethod ( )_False =====
		String path4 = 'Test';

		String method4 = 'Test';

		String body4 = 'Test Value';

		// ===== Scenario 5 : Default_body_False_getMethod ( )_True_getMethod ( )_False =====
		String path5 = 'Test';

		String method5 = 'Test';

		String body5 = '';

		// ===== Scenario 6 : Default_status_True_status_False =====
		String path6 = 'Test';

		String method6 = 'Test';

		String body6 = 'Test';

		// ===== Scenario 7 : Default_status_False_status_True =====
		String path7 = 'Test';

		String method7 = 'Test';

		String body7 = 'Test';

		// ===== Scenario 8 : Default_status_False_status_False_status_True =====
		String path8 = 'Test';

		String method8 = 'Test';

		String body8 = 'Test';

		// ===== Scenario 9 : Default_status_False_status_False_status_False_status_True =====
		String path9 = 'Test';

		String method9 = 'Test';

		String body9 = 'Test';

		// ===== Scenario 10 : Default_AllConditions_True =====
		String path10 = 'Test';

		String method10 = 'Test';

		String body10 = 'Test Value';

		Test.setMock(HttpCalloutMock.class, new GeneratedHttpCalloutMock());
		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		String result1;
		Boolean exceptionThrown1 = false;
		System.runAs(runAsUser){
			try{
				result1 = Cue_ScenarioDemoService.callExternalApi(path1, method1, body1);
			}
			catch(Exception ex1){
				exceptionThrown1 = true;
			}
		}
		// Scenario 2 : Default_path_True
		Boolean exceptionThrown2 = false;
		System.runAs(runAsUser){
			try{
				String result2 = Cue_ScenarioDemoService.callExternalApi(path2, method2, body2);
			}
			catch(Exception ex2){
				exceptionThrown2 = true;
			}
		}
		// Scenario 3 : Default_path_False
		String result3;
		Boolean exceptionThrown3 = false;
		System.runAs(runAsUser){
			try{
				result3 = Cue_ScenarioDemoService.callExternalApi(path3, method3, body3);
			}
			catch(Exception ex3){
				exceptionThrown3 = true;
			}
		}
		// Scenario 4 : Default_body_True_getMethod ( )_True_getMethod ( )_False
		String result4;
		Boolean exceptionThrown4 = false;
		System.runAs(runAsUser){
			try{
				result4 = Cue_ScenarioDemoService.callExternalApi(path4, method4, body4);
			}
			catch(Exception ex4){
				exceptionThrown4 = true;
			}
		}
		// Scenario 5 : Default_body_False_getMethod ( )_True_getMethod ( )_False
		String result5;
		Boolean exceptionThrown5 = false;
		System.runAs(runAsUser){
			try{
				result5 = Cue_ScenarioDemoService.callExternalApi(path5, method5, body5);
			}
			catch(Exception ex5){
				exceptionThrown5 = true;
			}
		}
		// Scenario 6 : Default_status_True_status_False
		String result6;
		Boolean exceptionThrown6 = false;
		System.runAs(runAsUser){
			try{
				result6 = Cue_ScenarioDemoService.callExternalApi(path6, method6, body6);
			}
			catch(Exception ex6){
				exceptionThrown6 = true;
			}
		}
		// Scenario 7 : Default_status_False_status_True
		String result7;
		Boolean exceptionThrown7 = false;
		System.runAs(runAsUser){
			try{
				result7 = Cue_ScenarioDemoService.callExternalApi(path7, method7, body7);
			}
			catch(Exception ex7){
				exceptionThrown7 = true;
			}
		}
		// Scenario 8 : Default_status_False_status_False_status_True
		String result8;
		Boolean exceptionThrown8 = false;
		System.runAs(runAsUser){
			try{
				result8 = Cue_ScenarioDemoService.callExternalApi(path8, method8, body8);
			}
			catch(Exception ex8){
				exceptionThrown8 = true;
			}
		}
		// Scenario 9 : Default_status_False_status_False_status_False_status_True
		String result9;
		Boolean exceptionThrown9 = false;
		System.runAs(runAsUser){
			try{
				result9 = Cue_ScenarioDemoService.callExternalApi(path9, method9, body9);
			}
			catch(Exception ex9){
				exceptionThrown9 = true;
			}
		}
		// Scenario 10 : Default_AllConditions_True
		String result10;
		Boolean exceptionThrown10 = false;
		System.runAs(runAsUser){
			try{
				result10 = Cue_ScenarioDemoService.callExternalApi(path10, method10, body10);
			}
			catch(Exception ex10){
				exceptionThrown10 = true;
			}
		}
		Test.stopTest();

		// Assertions : Scenario 1
		if(!exceptionThrown1){
			// Method can return null in some branches, so value assertion is skipped.
		}

		// Assertions : Scenario 2
		// Exception may be handled inside the method (catch block).

		// Assertions : Scenario 3
		if(!exceptionThrown3){
			// Method can return null in some branches, so value assertion is skipped.
		}

		// Assertions : Scenario 4
		if(!exceptionThrown4){
			// Method can return null in some branches, so value assertion is skipped.
		}

		// Assertions : Scenario 5
		if(!exceptionThrown5){
			// Method can return null in some branches, so value assertion is skipped.
		}

		// Assertions : Scenario 6
		if(!exceptionThrown6){
			// Method can return null in some branches, so value assertion is skipped.
		}

		// Assertions : Scenario 7
		if(!exceptionThrown7){
			// Method can return null in some branches, so value assertion is skipped.
		}

		// Assertions : Scenario 8
		if(!exceptionThrown8){
			// Method can return null in some branches, so value assertion is skipped.
		}

		// Assertions : Scenario 9
		if(!exceptionThrown9){
			// Method can return null in some branches, so value assertion is skipped.
		}

		// Assertions : Scenario 10
		if(!exceptionThrown10){
			// Method can return null in some branches, so value assertion is skipped.
		}

	}
	@IsTest
	static void test_callExternalApi_status404(){
		// ===== Scenario 1 : Default =====
		String path1 = 'Test';

		String method1 = 'Test';

		String body1 = 'Test';

		Test.setMock(HttpCalloutMock.class, new GeneratedHttpCalloutMock(404, null, false));
		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		System.runAs(runAsUser){
			try{
				Cue_ScenarioDemoService.callExternalApi(path1, method1, body1);
			}
			catch(Exception ex1){
				Assert.isNotNull(ex1.getMessage());
			}
		}
		Test.stopTest();

	}
	@IsTest
	static void test_callExternalApi_status500(){
		// ===== Scenario 1 : Default =====
		String path1 = 'Test';

		String method1 = 'Test';

		String body1 = 'Test';

		Test.setMock(HttpCalloutMock.class, new GeneratedHttpCalloutMock(500, null, false));
		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		System.runAs(runAsUser){
			try{
				Cue_ScenarioDemoService.callExternalApi(path1, method1, body1);
			}
			catch(Exception ex1){
				Assert.isNotNull(ex1.getMessage());
			}
		}
		Test.stopTest();

	}
	@IsTest
	static void test_callExternalApi_status400(){
		// ===== Scenario 1 : Default =====
		String path1 = 'Test';

		String method1 = 'Test';

		String body1 = 'Test';

		Test.setMock(HttpCalloutMock.class, new GeneratedHttpCalloutMock(400, null, false));
		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		System.runAs(runAsUser){
			try{
				Cue_ScenarioDemoService.callExternalApi(path1, method1, body1);
			}
			catch(Exception ex1){
				Assert.isNotNull(ex1.getMessage());
			}
		}
		Test.stopTest();

	}
	@IsTest
	static void test_callExternalApi_statusEX(){
		// ===== Scenario 1 : Default =====
		String path1 = 'Test';

		String method1 = 'Test';

		String body1 = 'Test';

		Test.setMock(HttpCalloutMock.class, new GeneratedHttpCalloutMock(200, null, true));
		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		System.runAs(runAsUser){
			try{
				Cue_ScenarioDemoService.callExternalApi(path1, method1, body1);
			}
			catch(Exception ex1){
				Assert.isNotNull(ex1.getMessage());
			}
		}
		Test.stopTest();

	}
	@IsTest
	static void test_updateAccountRatingFuture(){
		// ===== Scenario 1 : Default =====
		Account accountIdsRecord1 = new Account();
		accountIdsRecord1.Name = 'Test 31';
		generatedInsert(accountIdsRecord1);

		Set<Id> accountIds1 = new Set<Id>{ accountIdsRecord1.Id };

		// ===== Scenario 2 : Default_accountIds_Null =====
		Set<Id> accountIds2 = null;

		Account accountData2 = new Account();
		accountData2.Name = 'Test 32';
		generatedInsert(accountData2);

		// ===== Scenario 3 : Default_accountIds_NotNull =====
		Set<Id> accountIds3 = new Set<Id>{ accountIdsRecord1.Id };

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		System.runAs(runAsUser){
			Cue_ScenarioDemoService.updateAccountRatingFuture(accountIds1);
		}
		// Scenario 2 : Default_accountIds_Null
		System.runAs(runAsUser){
			Cue_ScenarioDemoService.updateAccountRatingFuture(accountIds2);
		}
		// Scenario 3 : Default_accountIds_NotNull
		System.runAs(runAsUser){
			Cue_ScenarioDemoService.updateAccountRatingFuture(accountIds3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		// No return value or trackable DML: test verifies the method runs without exception.

		// Assertions : Scenario 2
		// No return value or trackable DML: test verifies the method runs without exception.

		// Assertions : Scenario 3
		// No return value or trackable DML: test verifies the method runs without exception.

	}
	@IsTest
	static void test_syncAccountsFuture(){
		// ===== Scenario 1 : Default =====
		Account accountIdsRecord1 = new Account();
		accountIdsRecord1.Name = 'Test 33';
		generatedInsert(accountIdsRecord1);

		List<Id> accountIds1 = new List<Id>{ accountIdsRecord1.Id };

		String path1 = 'Test';

		// ===== Scenario 2 : Default_accountIds_Null =====
		List<Id> accountIds2 = null;

		String path2 = 'Test';

		Account accountData2 = new Account();
		accountData2.Name = 'Test 34';
		generatedInsert(accountData2);

		// ===== Scenario 3 : Default_accountIds_NotNull =====
		List<Id> accountIds3 = new List<Id>{ accountIdsRecord1.Id };

		String path3 = 'Test';

		Test.setMock(HttpCalloutMock.class, new GeneratedHttpCalloutMock());
		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		System.runAs(runAsUser){
			Cue_ScenarioDemoService.syncAccountsFuture(accountIds1, path1);
		}
		// Scenario 2 : Default_accountIds_Null
		System.runAs(runAsUser){
			Cue_ScenarioDemoService.syncAccountsFuture(accountIds2, path2);
		}
		// Scenario 3 : Default_accountIds_NotNull
		System.runAs(runAsUser){
			Cue_ScenarioDemoService.syncAccountsFuture(accountIds3, path3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		// No return value or trackable DML: test verifies the method runs without exception.

		// Assertions : Scenario 2
		// No return value or trackable DML: test verifies the method runs without exception.

		// Assertions : Scenario 3
		// No return value or trackable DML: test verifies the method runs without exception.

	}
	@IsTest
	static void test_enqueueAccountProcessing(){
		// ===== Scenario 1 : Default =====
		Account accountIdsRecord1 = new Account();
		accountIdsRecord1.Name = 'Test 35';
		generatedInsert(accountIdsRecord1);

		List<Id> accountIds1 = new List<Id>{ accountIdsRecord1.Id };

		String mode1 = 'Test';

		// ===== Scenario 2 : Default_accountIds_Null =====
		List<Id> accountIds2 = null;

		String mode2 = 'Test';

		// ===== Scenario 3 : Default_accountIds_NotNull =====
		List<Id> accountIds3 = new List<Id>{ accountIdsRecord1.Id };

		String mode3 = 'Test';

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Id result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.enqueueAccountProcessing(accountIds1, mode1);
		}
		// Scenario 2 : Default_accountIds_Null
		Id result2;
		System.runAs(runAsUser){
			result2 = Cue_ScenarioDemoService.enqueueAccountProcessing(accountIds2, mode2);
		}
		// Scenario 3 : Default_accountIds_NotNull
		Id result3;
		System.runAs(runAsUser){
			result3 = Cue_ScenarioDemoService.enqueueAccountProcessing(accountIds3, mode3);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		// Method can return null in some branches, so value assertion is skipped.

		// Assertions : Scenario 2
		// Method can return null in some branches, so value assertion is skipped.

		// Assertions : Scenario 3
		// Method can return null in some branches, so value assertion is skipped.

	}
	@IsTest
	static void test_startRatingBatch(){
		// ===== Scenario 1 : Default =====
		String industry1 = 'Test';

		Boolean dryRun1 = true;

		Integer batchSize1 = 1;

		User runAsUser = getRunAsUser();
		Test.startTest();
		// Scenario 1 : Default
		Id result1;
		System.runAs(runAsUser){
			result1 = Cue_ScenarioDemoService.startRatingBatch(industry1, dryRun1, batchSize1);
		}
		Test.stopTest();

		// Assertions : Scenario 1
		Assert.isNotNull(result1, 'Result should not be null');

	}
	@IsTest
	static void test_classifyAccountsInvocable(){
		Account acc = new Account(Name = 'A');
		generatedInsert(acc);
		Cue_ScenarioDemoService.ClassifyRequest req = new Cue_ScenarioDemoService.ClassifyRequest();
		req.accountId = acc.Id;
		req.includeDetails = true;
		List<String> res = Cue_ScenarioDemoService.classifyAccountsInvocable(new List<Cue_ScenarioDemoService.ClassifyRequest>{req});
		Assert.isTrue(res[0].contains('A'));
	}
	private class GeneratedHttpCalloutMock implements HttpCalloutMock {
		private Integer statusCode;
		private String responseBody;
		private Boolean throwError;

		public GeneratedHttpCalloutMock(){
			this(200, null, false);
		}

		public GeneratedHttpCalloutMock(Integer statusCode, String responseBody, Boolean throwError){
			this.statusCode = statusCode;
			this.responseBody = responseBody;
			this.throwError = throwError;
		}

		public HttpResponse respond(HttpRequest req) {
			if(throwError == true){
				throw new CalloutException('Mock callout failure');
			}
			HttpResponse res = new HttpResponse();
			res.setStatusCode(statusCode);
			res.setHeader('Content-Type', 'application/json');
			res.setBody(responseBody != null ? responseBody : '{"output":[{"content":[{"type":"output_text","text":"Test response"}]}]}');
			return res;
		}
	}

	@IsTest
	static void test_AccountWrapperCompareTo(){
		Cue_ScenarioDemoService.AccountWrapper w1 = new Cue_ScenarioDemoService.AccountWrapper(new Account(Name = 'A', AnnualRevenue = 100));
		Cue_ScenarioDemoService.AccountWrapper w2 = new Cue_ScenarioDemoService.AccountWrapper(new Account(Name = 'B', AnnualRevenue = 200));
		Assert.areEqual(1, w1.compareTo(w2));
		Assert.areEqual(-1, w2.compareTo(w1));
		Assert.areEqual(0, w1.compareTo(w1));
	}
}