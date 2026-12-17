// Design rules (class/method size, complexity) intentionally suppressed: code-generator class.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class MethodCodeBuilder {

    /*
     * Keeps test names of overloaded methods unique.
     * Call MethodCodeBuilder.reset() at the start of TestClassBuilder.build().
     */
    private static Set<String> usedTestNames = new Set<String>();

    private static void openRunAs(CodeWriter writer, Boolean runAs) {
        if (runAs) {
            writer.openBlock('System.runAs(runAsUser){');
        }
    }

    private static void closeRunAs(CodeWriter writer, Boolean runAs) {
        if (runAs) {
            writer.closeBlock();
        }
    }

    public static void reset() {
        System.debug('MethodCodeBuilder reset: ');
        usedTestNames = new Set<String>();
    }
    public static String buildMethod(String className, MethodInfo methodInfo) {

        String code = buildMethodInternal(className, methodInfo, null);

        if(
            methodInfo != null &&
            methodInfo.hasCallout == true &&
            String.isNotBlank(methodInfo.methodBody) &&
            methodInfo.methodBody.toLowerCase().contains('getstatuscode')
        ){
            for(String status : new List<String>{ '404', '500', '400', 'EX' }){
                code += buildMethodInternal(className, methodInfo, status);
            }
        }

        return code;
    }

    private static String mockCtor(String status){

        if(status == null){
            return 'new GeneratedHttpCalloutMock()';
        }

        if(status == 'EX'){
            return 'new GeneratedHttpCalloutMock(200, null, true)';
        }

        return 'new GeneratedHttpCalloutMock(' + status + ', null, false)';
    }

    private static String buildMethodInternal(String className, MethodInfo methodInfo, String mockStatus){
        System.debug('MethodCodeBuilder buildMethodInternal: ');
        List<ScenarioInfo> scenarios = ScenarioBuilder.build(methodInfo);

            if (mockStatus != null && scenarios.size() > 1) {
                scenarios = new List<ScenarioInfo>{ scenarios[0] };
            }

            String normalizedBody =
                String.isBlank(methodInfo.methodBody)
                ? ''
                : methodInfo.methodBody.toLowerCase().replace(' ', '');

            Boolean hasThrow = normalizedBody.contains('throw');
            Boolean hasCatch = normalizedBody.contains('catch(');
            Boolean isVoid = methodInfo.returnType == 'void';

            CodeWriter writer = new CodeWriter();
            writer.blankLine();
            writer.INDENT();

            writer.addLine('@IsTest');
            writer.openBlock(
                'static void ' +
                uniqueTestName(
                    mockStatus == null
                        ? methodInfo.methodName
                        : methodInfo.methodName + '_status' + mockStatus
                ) +
                '(){'
            );

            TestDataBuilder.resetRecordCache();
            // Phase 1: test data
            List<List<String>> argumentLists = new List<List<String>>();

            Integer index = 1;

            for (ScenarioInfo scenario : scenarios) {

                writer.addLine('// ===== Scenario ' + index + ' : ' + scenario.name + ' =====');

                argumentLists.add(
                    TestDataBuilder.build(
                        writer,
                        methodInfo,
                        new GeneratedObjectTracker(),
                        scenario,
                        index
                    )
                );

                index++;
            }

            // Phase 2: calls
            if (methodInfo.hasCallout == true) {
                writer.addLine(
                    'Test.setMock(HttpCalloutMock.class, ' + mockCtor(mockStatus) + ');'
                );
            }

            // Source runs in user mode: call the method as the runAs user (TestClassBuilder.buildRunAsHelper)
            Boolean runAs = TestClassBuilder.runAsEnabled == true;

            if (runAs) {
                writer.addLine('User runAsUser = getRunAsUser();');
            }

            writer.addLine('Test.startTest();');

            index = 1;

            for (ScenarioInfo scenario : scenarios) {

                List<String> arguments = argumentLists[index - 1];
                String resultVariable = 'result' + index;
                String flag = 'exceptionThrown' + index;
                String exceptionVariable = 'ex' + index;

                String methodCall =
                    className + '.' + methodInfo.methodName +
                    '(' + String.join(arguments, ', ') + ')';

                String callStatement =
                    isVoid
                    ? methodCall + ';'
                    : methodInfo.returnType + ' ' + resultVariable + ' = ' + methodCall + ';';

                writer.addLine('// Scenario ' + index + ' : ' + scenario.name);

                if (RestTestBuilder.isRest(methodInfo.methodName)) {
                    for (String line : RestTestBuilder.contextLines(methodInfo, arguments, index)) {
                        writer.addLine(line);
                    }
                }

                String preCall = AssertionBuilder.buildPreCall(methodInfo, index);

                if (String.isNotBlank(preCall)) {
                    writer.addLine(preCall);
                }

                if (mockStatus != null) {

                    openRunAs(writer, runAs);
                    writer.openBlock('try{');
                    writer.addLine(methodCall + ';');
                    writer.closeBlock();
                    writer.openBlock('catch(Exception ' + exceptionVariable + '){');
                    writer.addLine('Assert.isNotNull(' + exceptionVariable + '.getMessage());');
                    writer.closeBlock();
                    closeRunAs(writer, runAs);
                }
                else if (scenario.throwsException) {

                    writer.addLine('Boolean ' + flag + ' = false;');
                    openRunAs(writer, runAs);
                    writer.openBlock('try{');
                    writer.addLine(callStatement);
                    writer.closeBlock();
                    writer.openBlock('catch(Exception ' + exceptionVariable + '){');
                    writer.addLine(flag + ' = true;');

                    // A catch inside the method may wrap the exception: do not assert its type/message
                    if (!hasCatch) {

                        String shortType = getShortType(scenario.exceptionType);

                        if (String.isNotBlank(shortType)) {
                            writer.addLine(
                                'Assert.isTrue(' + exceptionVariable + '.getTypeName().endsWith(\'' + shortType +
                                '\'), \'Unexpected exception type: \' + ' + exceptionVariable + '.getTypeName());'
                            );
                        }

                        if (isSafeMessage(scenario)) {
                            writer.addLine(
                                'Assert.isTrue(' + exceptionVariable + '.getMessage().contains(\'' +
                                scenario.exceptionMessage +
                                '\'), \'Unexpected message: \' + ' + exceptionVariable + '.getMessage());'
                            );
                        }
                    }

                    writer.closeBlock();
                    closeRunAs(writer, runAs);
                }
                else if (hasThrow) {

                    // No flag, but the method may throw: swallow it, assertions run only when no exception
                    if (!isVoid) {
                        writer.addLine(methodInfo.returnType + ' ' + resultVariable + ';');
                    }

                    writer.addLine('Boolean ' + flag + ' = false;');
                    openRunAs(writer, runAs);
                    writer.openBlock('try{');
                    writer.addLine(isVoid ? methodCall + ';' : resultVariable + ' = ' + methodCall + ';');
                    writer.closeBlock();
                    writer.openBlock('catch(Exception ' + exceptionVariable + '){');
                    writer.addLine(flag + ' = true;');
                    writer.closeBlock();
                    closeRunAs(writer, runAs);

                    String postCallThrow = AssertionBuilder.buildPostCall(methodInfo, index);

                    if (String.isNotBlank(postCallThrow)) {
                        writer.addLine(postCallThrow);
                    }
                } else {

                    if (runAs) {
                        // Declare the result variable outside so the assertions can use it
                        if (!isVoid) {
                            writer.addLine(methodInfo.returnType + ' ' + resultVariable + ';');
                        }
                        openRunAs(writer, true);
                        writer.addLine(isVoid ? methodCall + ';' : resultVariable + ' = ' + methodCall + ';');
                        closeRunAs(writer, true);
                    } else {
                        writer.addLine(callStatement);
                    }

                    String postCall = AssertionBuilder.buildPostCall(methodInfo, index);

                    if (String.isNotBlank(postCall)) {
                        writer.addLine(postCall);
                    }
                }

                index++;
            }

            writer.addLine('Test.stopTest();');
            writer.blankLine();

            // Phase 3: assertions
            index = 1;

            for (ScenarioInfo scenario : scenarios) {

                if (mockStatus != null) {
                    index++;
                    continue;
                }

                writer.addLine('// Assertions : Scenario ' + index);

                if (scenario.throwsException) {

                    if (hasCatch) {
                        writer.addLine('// Exception may be handled inside the method (catch block).');
                    }
                    else {
                        writer.addLine(
                            'Assert.isTrue(exceptionThrown' + index + ', \'Exception expected\');'
                        );
                    }
                }
                else {

                    String assertion = AssertionBuilder.build(methodInfo, 'result' + index, index);

                    if (String.isNotBlank(assertion)) {

                        if (hasThrow) {
                            writer.openBlock('if(!exceptionThrown' + index + '){');
                            writer.addLine(assertion);
                            writer.closeBlock();
                        }
                        else {
                            writer.addLine(assertion);
                        }
                    }
                }

                writer.blankLine();

                index++;
            }

            writer.closeBlock();

            return writer.build();
    }

    private static String uniqueTestName(String methodName) {
        System.debug('MethodCodeBuilder uniqueTestName: ');
        String baseName = 'test_' + methodName;
        String name = baseName;
        Integer suffix = 2;

        // Overloaded methods: test_save, test_save_2 ...
        while (usedTestNames.contains(name.toLowerCase())) {
            name = baseName + '_' + suffix;
            suffix++;
        }

        usedTestNames.add(name.toLowerCase());

        return name;
    }

    private static String getShortType(String exceptionType) {
        System.debug('MethodCodeBuilder getShortType: ');
        if (String.isBlank(exceptionType)) {
            return null;
        }

        Integer dot = exceptionType.lastIndexOf('.');

        return dot >= 0
            ? exceptionType.substring(dot + 1)
            : exceptionType;
    }

    /*AuraHandledException.getMessage() in a test returns 'Script-thrown exception'
      aape chhe, ane quote/backslash vala message escape karva ma risky chhe,
      etle tyare message assert skip thay chhe.*/
    private static Boolean isSafeMessage(ScenarioInfo scenario) {
        System.debug('MethodCodeBuilder isSafeMessage: ');
        if (
            scenario == null ||
            String.isBlank(scenario.exceptionMessage) ||
            scenario.exceptionType == 'AuraHandledException'
        ) {
            return false;
        }

        return
            !scenario.exceptionMessage.contains('\'') &&
            !scenario.exceptionMessage.contains('\\');
    }
}