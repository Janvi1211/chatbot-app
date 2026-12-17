@IsTest
private class Cue_MultiUserReportsScheduler_Test {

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
	static void test_scheduler_execution(){

		Test.startTest();

		String jobId = System.schedule(
			'Test Cue_MultiUserReportsScheduler',
			'0 0 0 1 1 ? 2099',
			new Cue_MultiUserReportsScheduler()
		);

		Test.stopTest();

		System.assertNotEquals(
			null,
			jobId
		);

		CronTrigger cronJob = [
			SELECT Id, CronJobDetail.Name
			FROM CronTrigger
			WHERE Id = :jobId
		];

		System.assertNotEquals(
			null,
			cronJob
		);
	}
}