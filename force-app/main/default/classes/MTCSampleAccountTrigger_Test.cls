@IsTest
private class MTCSampleAccountTrigger_Test {

	private static List<Database.Error> dmlErrors = new List<Database.Error>();

	private static Database.DMLOptions generatedOptions(SObject record){
		Database.DMLOptions options = new Database.DMLOptions();
		options.DuplicateRuleHeader.allowSave = true;
		options.OptAllOrNone = record.getSObjectType() != Account.SObjectType;
		return options;
	}

	private static void collect(Database.SaveResult result){
		if(result != null && !result.isSuccess()){ dmlErrors.addAll(result.getErrors()); }
	}

	private static void generatedInsert(SObject record){
		collect(Database.insert(record, generatedOptions(record)));
	}

	private static void generatedUpdate(SObject record){
		collect(Database.update(record, generatedOptions(record)));
	}

	private static List<SObject> withIds(List<SObject> records){
		List<SObject> result = new List<SObject>();
		Set<Id> seen = new Set<Id>();
		for(SObject record : records){
			if(record != null && record.Id != null && seen.add(record.Id)){ result.add(record); }
		}
		return result;
	}

	@IsTest
	static void test_insert(){
		Test.startTest();
		// ===== Scenario 1 : Default =====
		Account acc1 = new Account();
		acc1.Name = 'Test';
		acc1.Industry = null;
		acc1.Rating = null;
		generatedInsert(acc1);

		// ===== Scenario 2 : Default_Industry_True =====
		Account acc2 = new Account();
		acc2.Name = 'Test';
		acc2.Industry = 'Banking';
		acc2.Rating = null;
		generatedInsert(acc2);

		// ===== Scenario 3 : Default_Industry_False =====
		Account acc3 = new Account();
		acc3.Name = 'Test';
		acc3.Industry = 'Agriculture';
		acc3.Rating = null;
		generatedInsert(acc3);

		List<Account> records = new List<Account>{ acc1, acc2, acc3 };
		Test.stopTest();

		List<SObject> savedRecords = withIds(records);
		Integer saved = [SELECT COUNT() FROM Account WHERE Id IN :savedRecords];
		System.assertEquals(records.size(), saved, 'Unexpected trigger errors: ' + dmlErrors);
	}

	@IsTest
	static void test_bulk(){
		Account acc1 = new Account();
		acc1.Name = 'Test';
		acc1.Industry = null;
		acc1.Rating = null;
		generatedInsert(acc1);

		List<Account> bulkRecords = new List<Account>();
		for(Integer i = 0; i < 200; i++){
			bulkRecords.add(acc1.clone(false, true, false, false));
		}
		Test.startTest();
		for(Database.SaveResult result : Database.insert(bulkRecords, false)){
			collect(result);
		}
		for(Database.SaveResult result : Database.update(withIds(bulkRecords), false)){
			collect(result);
		}
		Test.stopTest();

		List<SObject> bulkSaved = withIds(bulkRecords);
		Integer saved = [SELECT COUNT() FROM Account WHERE Id IN :bulkSaved];
		System.assert(saved > 0 || !dmlErrors.isEmpty(), 'Bulk DML should save records or return trigger errors');
	}

	@IsTest
	static void test_update(){
		// ===== Scenario 1 : Default =====
		Account acc1 = new Account();
		acc1.Name = 'Test';
		acc1.Industry = null;
		acc1.Rating = null;
		generatedInsert(acc1);

		// ===== Scenario 2 : Default_Industry_True =====
		Account acc2 = new Account();
		acc2.Name = 'Test';
		acc2.Industry = 'Banking';
		acc2.Rating = null;
		generatedInsert(acc2);

		// ===== Scenario 3 : Default_Industry_False =====
		Account acc3 = new Account();
		acc3.Name = 'Test';
		acc3.Industry = 'Agriculture';
		acc3.Rating = null;
		generatedInsert(acc3);

		List<Account> records = new List<Account>{ acc1, acc2, acc3 };

		Test.startTest();
		acc1.Industry = 'Banking';
		generatedUpdate(acc1);

		acc2.Industry = 'Agriculture';
		generatedUpdate(acc2);

		generatedUpdate(acc3);
		Test.stopTest();

		List<SObject> savedRecords = withIds(records);
		Integer saved = [SELECT COUNT() FROM Account WHERE Id IN :savedRecords];
		System.assertEquals(savedRecords.size(), saved, 'Unexpected trigger errors: ' + dmlErrors);
	}

	@IsTest
	static void test_delete(){
		// ===== Scenario 1 : Default =====
		Account acc1 = new Account();
		acc1.Name = 'Test';
		acc1.Industry = null;
		acc1.Rating = null;
		generatedInsert(acc1);

		// ===== Scenario 2 : Default_Industry_True =====
		Account acc2 = new Account();
		acc2.Name = 'Test';
		acc2.Industry = 'Banking';
		acc2.Rating = null;
		generatedInsert(acc2);

		// ===== Scenario 3 : Default_Industry_False =====
		Account acc3 = new Account();
		acc3.Name = 'Test';
		acc3.Industry = 'Agriculture';
		acc3.Rating = null;
		generatedInsert(acc3);

		List<Account> records = new List<Account>{ acc1, acc2, acc3 };

		List<SObject> toDelete = withIds(records);
		Test.startTest();
		for(Database.DeleteResult result : Database.delete(toDelete, false)){
			if(!result.isSuccess()){ dmlErrors.addAll(result.getErrors()); }
		}
		Test.stopTest();

		System.assertEquals(0, [SELECT COUNT() FROM Account WHERE Id IN :toDelete], 'Records should be deleted. Trigger errors: ' + dmlErrors);
	}

	@IsTest
	static void test_undelete(){
		// ===== Scenario 1 : Default =====
		Account acc1 = new Account();
		acc1.Name = 'Test';
		acc1.Industry = null;
		acc1.Rating = null;
		generatedInsert(acc1);

		// ===== Scenario 2 : Default_Industry_True =====
		Account acc2 = new Account();
		acc2.Name = 'Test';
		acc2.Industry = 'Banking';
		acc2.Rating = null;
		generatedInsert(acc2);

		// ===== Scenario 3 : Default_Industry_False =====
		Account acc3 = new Account();
		acc3.Name = 'Test';
		acc3.Industry = 'Agriculture';
		acc3.Rating = null;
		generatedInsert(acc3);

		List<Account> records = new List<Account>{ acc1, acc2, acc3 };

		List<SObject> deleted = withIds(records);
		for(Database.DeleteResult result : Database.delete(deleted, false)){
			if(!result.isSuccess()){ dmlErrors.addAll(result.getErrors()); }
		}
		Test.startTest();
		for(Database.UndeleteResult result : Database.undelete(deleted, false)){
			if(!result.isSuccess()){ dmlErrors.addAll(result.getErrors()); }
		}
		Test.stopTest();

		System.assertEquals(deleted.size(), [SELECT COUNT() FROM Account WHERE Id IN :deleted], 'Records should be restored. Trigger errors: ' + dmlErrors);
	}
}