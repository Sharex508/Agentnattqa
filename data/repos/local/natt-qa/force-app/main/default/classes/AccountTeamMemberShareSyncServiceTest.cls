@IsTest
private class AccountTeamMemberShareSyncServiceTest {
    @IsTest
    static void createsAndRemovesSharesFromAccountTeamMembership() {
        User teamUser = createStandardUser('atsync1');

        Account account = new Account(
            Name = 'Strategic Test Account',
            NATT_Organization__c = 'CTB',
            NATT_Region__c = 'Southeast'
        );
        insert account;

        Opportunity opportunity = new Opportunity(
            Name = 'Strategic Test Opportunity',
            AccountId = account.Id,
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30)
        );
        insert opportunity;

        Strategic_View__c strategicView = new Strategic_View__c(
            Account__c = account.Id,
            Opportunity__c = opportunity.Id,
            Notes__c = 'Confidential planning notes.'
        );
        insert strategicView;

        AccountTeamMember atm = new AccountTeamMember(
            AccountId = account.Id,
            UserId = teamUser.Id,
            TeamMemberRole = 'EAM - NATT',
            OpportunityAccessLevel = 'Edit',
            ContactAccessLevel = 'Read',
            CaseAccessLevel = 'None'
        );

        Test.startTest();
        insert atm;
        Test.stopTest();

        List<OpportunityShare> opportunityShares = [
            SELECT Id, OpportunityAccessLevel, RowCause
            FROM OpportunityShare
            WHERE OpportunityId = :opportunity.Id
            AND UserOrGroupId = :teamUser.Id
            AND RowCause = :Schema.OpportunityShare.RowCause.Manual
        ];
        System.assertEquals(1, opportunityShares.size(), 'Expected one opportunity share row for team user.');
        System.assertEquals('Edit', opportunityShares[0].OpportunityAccessLevel, 'Opportunity share should use Edit level.');

        List<Strategic_View__Share> strategicShares = [
            SELECT Id, AccessLevel, RowCause
            FROM Strategic_View__Share
            WHERE ParentId = :strategicView.Id
            AND UserOrGroupId = :teamUser.Id
            AND RowCause = :Schema.Strategic_View__Share.RowCause.Manual
        ];
        System.assertEquals(1, strategicShares.size(), 'Expected one strategic view share row for team user.');
        System.assertEquals('Edit', strategicShares[0].AccessLevel, 'Strategic View share should use Edit level.');

        Integer grantAuditCount = [
            SELECT COUNT()
            FROM Strategic_View_Access_Audit__c
            WHERE Account__c = :account.Id
            AND Team_Member_User__c = :teamUser.Id
            AND Action__c = 'Grant'
        ];
        System.assert(grantAuditCount >= 2, 'Expected grant audit records for opportunity and strategic view sharing.');

        delete atm;

        Integer opportunityShareCountAfterDelete = [
            SELECT COUNT()
            FROM OpportunityShare
            WHERE OpportunityId = :opportunity.Id
            AND UserOrGroupId = :teamUser.Id
            AND RowCause = :Schema.OpportunityShare.RowCause.Manual
        ];
        System.assertEquals(0, opportunityShareCountAfterDelete, 'Opportunity shares should be removed on team removal.');

        Integer strategicShareCountAfterDelete = [
            SELECT COUNT()
            FROM Strategic_View__Share
            WHERE ParentId = :strategicView.Id
            AND UserOrGroupId = :teamUser.Id
            AND RowCause = :Schema.Strategic_View__Share.RowCause.Manual
        ];
        System.assertEquals(0, strategicShareCountAfterDelete, 'Strategic View shares should be removed on team removal.');

        Integer revokeAuditCount = [
            SELECT COUNT()
            FROM Strategic_View_Access_Audit__c
            WHERE Account__c = :account.Id
            AND Team_Member_User__c = :teamUser.Id
            AND Action__c = 'Revoke'
        ];
        System.assert(revokeAuditCount >= 2, 'Expected revoke audit records for opportunity and strategic view sharing.');
    }

    private static User createStandardUser(String uniqueTag) {
        Profile profile = [
            SELECT Id
            FROM Profile
            WHERE UserType = 'Standard'
            LIMIT 1
        ];

        String unique = String.valueOf(DateTime.now().getTime());
        User userRow = new User(
            LastName = 'ATMShare',
            Alias = 'atsh',
            Email = 'atmshare+' + uniqueTag + '+' + unique + '@example.com',
            Username = 'atmshare+' + uniqueTag + '+' + unique + '@example.com',
            CommunityNickname = 'atmshare' + uniqueTag + unique,
            TimeZoneSidKey = 'America/New_York',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId = profile.Id
        );
        insert userRow;
        return userRow;
    }
}