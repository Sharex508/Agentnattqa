@IsTest
private class PromptIntegrationControllersTest {
    @IsTest
    static void gptOssClient_covers_feature_explain_generic_and_error_paths() {
        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"final_answer":"Feature explain ok"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());

        Map<String, Object> evidence = new Map<String, Object>{
            'record' => new Map<String, Object>{
                'Id' => '001000000000001AAA',
                'attributes' => new Map<String, Object>{'type' => 'Account'}
            }
        };
        GptOssClient.InvokeOptions direct = new GptOssClient.InvokeOptions();
        direct.endpointUrl = 'https://example.com/sf-repo-ai/ask';
        direct.model = 'model-a';

        GptOssClient.InvokeResult first = GptOssClient.invoke('Question', evidence, direct);
        System.assertEquals('Feature explain ok', first.answer);
        System.assert(PromptHttpMock.lastEndpoint.contains('/sf-repo-ai/feature-explain'));
        Map<String, Object> bodyOne = (Map<String, Object>) JSON.deserializeUntyped(PromptHttpMock.lastBody);
        System.assertEquals('Question', bodyOne.get('prompt'));
        System.assert(bodyOne.containsKey('data'));

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"choices":[{"message":{"content":"Generic chat ok"}}]}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());

        GptOssClient.InvokeOptions generic = new GptOssClient.InvokeOptions();
        generic.endpointUrl = 'https://api.example.com/v1/chat/completions';
        generic.namedCredential = 'NC_TEST';
        generic.apiPath = '/v1/chat/completions';
        generic.model = 'model-b';
        generic.temperature = 0.5;
        GptOssClient.InvokeResult second = GptOssClient.invoke('Generic question', evidence, generic);
        System.assertEquals('Generic chat ok', second.answer);
        Map<String, Object> bodyTwo = (Map<String, Object>) JSON.deserializeUntyped(PromptHttpMock.lastBody);
        System.assert(bodyTwo.containsKey('messages'));
        System.assertEquals('model-b', bodyTwo.get('model'));

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 500;
        PromptHttpMock.responseBody = 'failed';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        Boolean gptFailureRaised = false;
        try {
                GptOssClient.invoke('Bad', new Map<String, Object>(), new GptOssClient.InvokeOptions());
            } catch (Exception ex) {
            gptFailureRaised = true;
        }
        System.assertEquals(true, gptFailureRaised);
    }

    @IsTest
    static void agentFeatureController_covers_search_explain_story_and_error_paths() {
        Id accountId = Id.valueOf('001000000000001AAA');

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"response":"Search answer","components":[{"kind":"ApexClass","name":"PromptRunnerService","path":"classes/PromptRunnerService.cls"}] }';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        AgentFeatureController.FeatureResponse searchResp = AgentFeatureController.runFeature(
            'search',
            'where is prompt runner used',
            null,
            'https://example.com/sf-repo-ai/ask',
            'search-model',
            accountId,
            'Account'
        );
        System.assertEquals('SEARCH', searchResp.feature);
        System.assertEquals(false, searchResp.requiresApproval);
        System.assertEquals('Search answer', searchResp.responseText);
        System.assertEquals(1, searchResp.components.size());
        System.assert(searchResp.endpointUsed.contains('/sf-repo-ai/ask'));
        Map<String, Object> searchBody = (Map<String, Object>) JSON.deserializeUntyped(PromptHttpMock.lastBody);
        System.assertEquals('where is prompt runner used', searchBody.get('question'));
        System.assertEquals('Account', searchBody.get('object_api_name'));

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"answer":"Explain answer"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        AgentFeatureController.FeatureResponse explainResp = AgentFeatureController.runFeature(
            'feature_explain',
            'Explain this feature',
            'normal',
            'https://example.com/sf-repo-ai/feature-explain',
            'explain-model',
            accountId,
            'Account'
        );
        System.assertEquals('FEATURE_EXPLAIN', explainResp.feature);
        System.assertEquals(false, explainResp.requiresApproval);
        System.assertEquals('Explain answer', explainResp.responseText);
        Map<String, Object> explainBody = (Map<String, Object>) JSON.deserializeUntyped(PromptHttpMock.lastBody);
        System.assert(explainBody.containsKey('data'));

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"response":"Story answer","initial_analysis":"Draft plan"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        AgentFeatureController.FeatureResponse storyResp = AgentFeatureController.runFeature(
            'user_story',
            'Build a new prompt runner story',
            'debug_logs',
            'https://example.com/sf-repo-ai/user-story-analyze',
            'story-model',
            null,
            null
        );
        System.assertEquals('USER_STORY', storyResp.feature);
        System.assertEquals(true, storyResp.requiresApproval);
        System.assertEquals('PLAN_READY', storyResp.approvalStage);
        System.assertEquals(3, storyResp.approvalSteps.size());
        System.assertEquals('DEBUG_LOGS', storyResp.mode);
        System.assertEquals('Draft plan', storyResp.initialAnalysis);
        Boolean foundDebugWarning = false;
        for (String warning : storyResp.warnings) {
            if (warning != null && warning.contains('Debug logs captured')) {
                foundDebugWarning = true;
                break;
            }
        }
        System.assertEquals(true, foundDebugWarning);
        Map<String, Object> storyBody = (Map<String, Object>) JSON.deserializeUntyped(PromptHttpMock.lastBody);
        System.assertEquals('Build a new prompt runner story', storyBody.get('story'));
        System.assert(storyBody.containsKey('logs'));


        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"response":"Test script answer","initial_analysis":"Test plan"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        AgentFeatureController.FeatureResponse testScriptResp = AgentFeatureController.runFeature(
            'test_script',
            'As a sales user, I want test coverage.',
            'normal',
            'https://example.com/sf-repo-ai/user-story-analyze',
            'test-model',
            null,
            null
        );
        System.assertEquals('TEST_SCRIPT', testScriptResp.feature);
        System.assertEquals(true, testScriptResp.requiresApproval);
        System.assertEquals('PLAN_READY', testScriptResp.approvalStage);
        System.assertEquals(3, testScriptResp.approvalSteps.size());
        Map<String, Object> testScriptBody = (Map<String, Object>) JSON.deserializeUntyped(PromptHttpMock.lastBody);
        System.assertEquals('test_script_generation', testScriptBody.get('task'));
        System.assert(String.valueOf(testScriptBody.get('story')).contains('Generate Salesforce test scripts'));

        Boolean blankInputRaised = false;
        try {
            AgentFeatureController.runFeature('search', null, null, null, null, null, null);
        } catch (Exception ex) {
            blankInputRaised = true;
        }
        System.assertEquals(true, blankInputRaised);

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 500;
        PromptHttpMock.responseBody = 'bad';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        Boolean apiFailureRaised = false;
        try {
                AgentFeatureController.runFeature('search', 'bad request', null, 'https://example.com/sf-repo-ai/ask', null, null, null);
            } catch (Exception ex) {
            apiFailureRaised = true;
        }
        System.assertEquals(true, apiFailureRaised);
    }

    @IsTest
    static void getEnvironmentContext_returns_runtime_org_details() {
        AgentFeatureController.EnvironmentContext context = AgentFeatureController.getEnvironmentContext();
        System.assertNotEquals(null, context);
        System.assertNotEquals(null, context.orgId);
        System.assertEquals(UserInfo.getOrganizationId(), context.orgId);
        System.assertNotEquals(null, context.orgName);
        System.assert(context.orgDomainUrl.startsWith('http'));
        System.assertNotEquals(null, context.endpointBase);
        System.assertNotEquals(null, context.endpointSource);
        System.assertNotEquals(null, context.namedCredential);
    }

    @IsTest
    static void extractEndpointBase_strips_repo_path_and_trailing_slash() {
        System.assertEquals(
            'https://picky-wabbly-shaunna.ngrok-free.dev',
            AgentFeatureController.extractEndpointBase('https://picky-wabbly-shaunna.ngrok-free.dev/sf-repo-ai/user-story-analyze')
        );
        System.assertEquals(
            'https://picky-wabbly-shaunna.ngrok-free.dev',
            AgentFeatureController.extractEndpointBase('https://picky-wabbly-shaunna.ngrok-free.dev/')
        );
        System.assertEquals(
            'callout:NC_GPT_OSS',
            AgentFeatureController.extractEndpointBase('callout:NC_GPT_OSS')
        );
    }

    @IsTest
    static void agentFeatureController_covers_repo_setup_endpoints() {
        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"provider":"bitbucket","connected":false,"status":"needs_auth","auth_mode":"none","login_url":"https://bitbucket.example.com/connect","message":"Connect Bitbucket first.","has_client_config":true}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        AgentFeatureController.RepoConnectStatus connectStatus = AgentFeatureController.getBitbucketConnectStatus();
        System.assertEquals('bitbucket', connectStatus.provider);
        System.assertEquals(false, connectStatus.connected);
        System.assertEquals('needs_auth', connectStatus.status);
        System.assertEquals('https://bitbucket.example.com/connect', connectStatus.loginUrl);
        System.assert(PromptHttpMock.lastEndpoint.contains('/sf-repo-ai/repos/connect/bitbucket/status'));

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"status":"MISSING_INPUTS","provider":"bitbucket","connected":false,"missing_inputs":["clone_url","bitbucket_connection"],"message":"Repo initialization is blocked.","defaults":{"provider":"bitbucket","branch":null,"name":"demo-project"},"next_actions":["Provide the repository clone URL.","Start Bitbucket connect."]}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        AgentFeatureController.RepoInitializeResult missing = AgentFeatureController.initializeRepo('bitbucket', null, null, null);
        System.assertEquals('MISSING_INPUTS', missing.status);
        System.assertEquals(2, missing.missingInputs.size());
        System.assertEquals('demo-project', missing.defaultName);
        System.assert(PromptHttpMock.lastEndpoint.contains('/sf-repo-ai/repos/initialize'));
        System.assertEquals(true, PromptHttpMock.lastBody.contains('"provider":"bitbucket"'));

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"active_repo_path":"/tmp/repos/bitbucket/demo","source":{"source_id":"src-1","provider":"bitbucket","name":"demo-project","clone_url":"https://bitbucket.org/workspace/demo.git","branch":"atlasqa","local_path":"/tmp/repos/bitbucket/demo","is_active":true,"metadata_root":"/tmp/repos/bitbucket/demo/force-app/main/default","validation_status":"VALID","last_sync_status":"SUCCEEDED","last_index_status":"SUCCEEDED","docs_count":10,"objects_count":2,"fields_count":5,"classes_count":1,"triggers_count":0,"flows_count":1}}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        AgentFeatureController.ActiveRepoContext active = AgentFeatureController.getActiveRepoContext();
        System.assertEquals('/tmp/repos/bitbucket/demo', active.activeRepoPath);
        System.assertNotEquals(null, active.source);
        System.assertEquals('demo-project', active.source.name);
        System.assertEquals('atlasqa', active.source.branch);
        System.assertEquals(10, active.source.docsCount);
        System.assert(PromptHttpMock.lastEndpoint.contains('/sf-repo-ai/repos/active'));
    }

    @IsTest
    static void agentFeatureController_covers_environment_setup_endpoints() {
        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"run_id":"setup-1","project_namespace":"natt-qa","status":"WAITING_INPUT","message":"Repository URL is required.","provider":"bitbucket","clone_url":"","branch":"","name":"","start_ngrok":true,"current_step":"repo_access","backend_reachable":true,"run_exists":true,"backend_instance":"test-host","requires_user_input":true,"missing_inputs":["clone_url"],"next_actions":["Enter the Salesforce repository clone URL and start setup again."],"steps":[{"key":"repo_access","label":"Repository Access","status":"WAITING_INPUT","message":"Repository URL is required."}],"logs":[{"ts":"2026-04-21T00:00:00Z","message":"Repository URL is required."}],"created_ts":"2026-04-21T00:00:00Z","updated_ts":"2026-04-21T00:00:00Z"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        AgentFeatureController.EnvironmentSetupStatus started = AgentFeatureController.startEnvironmentSetup('bitbucket', null, null, null, true, null, 'natt-qa');
        System.assertEquals('setup-1', started.runId);
        System.assertEquals('natt-qa', started.projectNamespace);
        System.assertEquals('WAITING_INPUT', started.status);
        System.assertEquals(true, started.requiresUserInput);
        System.assertEquals(true, started.backendReachable);
        System.assertEquals(true, started.runExists);
        System.assertEquals(1, started.missingInputs.size());
        System.assertEquals(1, started.steps.size());
        System.assert(PromptHttpMock.lastEndpoint.contains('/sf-repo-ai/projects/natt-qa/setup/start'));

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"run_id":"setup-1","project_namespace":"natt-qa","status":"READY","message":"Environment setup completed successfully.","provider":"bitbucket","clone_url":"https://bitbucket.org/workspace/demo.git","branch":"main","name":"demo","start_ngrok":true,"current_step":"ngrok","backend_reachable":true,"run_exists":true,"backend_instance":"test-host","requires_user_input":false,"missing_inputs":[],"next_actions":["Use the active repo for analysis, prompt runs, and development flows."],"active_repo_path":"/tmp/repos/bitbucket/demo","health_url":"http://127.0.0.1:8001/sf-repo-ai/health","ngrok_public_url":"https://demo.ngrok-free.dev","steps":[{"key":"build_graph","label":"Build Dependency Graph","status":"SUCCEEDED","message":"Done."}],"logs":[{"ts":"2026-04-21T00:10:00Z","message":"Done."}],"created_ts":"2026-04-21T00:00:00Z","updated_ts":"2026-04-21T00:10:00Z"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        AgentFeatureController.EnvironmentSetupStatus status = AgentFeatureController.getEnvironmentSetupStatus('setup-1', 'natt-qa');
        System.assertEquals('READY', status.status);
        System.assertEquals('natt-qa', status.projectNamespace);
        System.assertEquals('https://demo.ngrok-free.dev', status.ngrokPublicUrl);
        System.assertEquals('/tmp/repos/bitbucket/demo', status.activeRepoPath);
        System.assertEquals(1, status.steps.size());
        System.assertEquals(1, status.logLines.size());
        System.assert(PromptHttpMock.lastEndpoint.contains('/sf-repo-ai/projects/natt-qa/setup/status?run_id=setup-1'));
    }

    @IsTest
    static void gptOssClient_covers_default_invoke_and_answer_variants() {
        Map<String, Object> evidence = new Map<String, Object>{
            'record' => new Map<String, Object>{
                'Id' => '001000000000001AAA',
                'attributes' => new Map<String, Object>{'type' => 'Account'}
            }
        };

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"response":"Response value"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        GptOssClient.InvokeResult defaultResult = GptOssClient.invoke('Default question', null);
        System.assertEquals('Response value', defaultResult.answer);

        GptOssClient.InvokeOptions ncOptions = new GptOssClient.InvokeOptions();
        ncOptions.namedCredential = 'NC_TEST';
        ncOptions.apiPath = 'v1/chat/completions';
        ncOptions.model = 'model-c';

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"answer":"Answer value"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        GptOssClient.disableConfigEndpointForTests = true;
        GptOssClient.InvokeResult answerResult = GptOssClient.invoke('Answer question', evidence, ncOptions);
        System.assertEquals('Answer value', answerResult.answer);
        System.assertEquals(true, answerResult.endpointUsed.startsWith('callout:NC_TEST/'));

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"output_text":"Output text value"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        System.assertEquals('Output text value', GptOssClient.invoke('Output question', evidence, ncOptions).answer);

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"choices":[{"text":"Choice text value"}]}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        System.assertEquals('Choice text value', GptOssClient.invoke('Choice question', evidence, ncOptions).answer);

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '"Raw string body"';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        System.assertEquals('\"Raw string body\"', GptOssClient.invoke('Raw question', evidence, ncOptions).answer);

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        System.assertEquals('', GptOssClient.invoke('Blank question', evidence, ncOptions).answer);

        GptOssClient.disableAskNormalizationForTests = true;
        GptOssClient.InvokeOptions askOptions = new GptOssClient.InvokeOptions();
        askOptions.namedCredential = 'NC_TEST';
        askOptions.apiPath = '/sf-repo-ai/ask';
        askOptions.model = 'ask-model';

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"foo":"bar"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        GptOssClient.InvokeResult askResult = GptOssClient.invoke('Ask branch question', evidence, askOptions);
        System.assertEquals('{"foo":"bar"}', askResult.answer);
        Map<String, Object> askBody = (Map<String, Object>) JSON.deserializeUntyped(PromptHttpMock.lastBody);
        System.assertEquals('Ask branch question', askBody.get('question'));
        System.assertEquals('001000000000001AAA', askBody.get('record_id'));
        System.assertEquals('Account', askBody.get('object_api_name'));

        GptOssClient.disableConfigEndpointForTests = false;
        GptOssClient.disableAskNormalizationForTests = false;
    }

}