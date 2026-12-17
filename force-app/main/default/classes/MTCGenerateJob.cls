/**
 * Generates a test class body asynchronously (Queueable).
 *
 * Large source classes can exceed the 10 s synchronous CPU limit during generation.
 * A Queueable gets the asynchronous limits (60 s CPU, 12 MB heap). It makes no callouts:
 * the generated body is stored in a ContentVersion and the LWC then saves it through
 * AITestGeneratorController.checkAsyncGeneration (a synchronous call, so the user's
 * session is available for the Tooling API).
 */
public with sharing class MTCGenerateJob implements Queueable {

    public static final String TITLE_PREFIX = 'MTC_GEN_';

    private final String sourceName;

    public MTCGenerateJob(String sourceName) {
        this.sourceName = sourceName;
    }

    public void execute(QueueableContext context) {
        SObject source = AITestGeneratorController.loadSource(sourceName);

        if (source == null) {
            // Job fails: the message is shown from AsyncApexJob.ExtendedStatus
            throw new GenerationException('Apex class/trigger not found: ' + sourceName);
        }

        String sourceBody = (String) source.get('Body');

        if (String.isBlank(sourceBody)) {
            throw new GenerationException('Apex source body is empty: ' + sourceName);
        }

        String generatedBody = AITestGeneratorController.buildTestBody(sourceName, sourceBody);

        if (String.isBlank(generatedBody)) {
            throw new GenerationException('Test class generator returned empty code for ' + sourceName);
        }

        ContentVersion version = new ContentVersion(
            Title = TITLE_PREFIX + context.getJobId(),
            PathOnClient = sourceName + SetupConstants.TEST_SUFFIX + '.cls',
            VersionData = Blob.valueOf(generatedBody),
            Description = sourceName
        );

        // Temporary file owned by the running user; deleted after it is saved
        Database.insert(version, AccessLevel.SYSTEM_MODE);
    }

    public class GenerationException extends Exception {}
}