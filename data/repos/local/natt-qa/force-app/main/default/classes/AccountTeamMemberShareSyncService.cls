public with sharing class AccountTeamMemberShareSyncService {
    private static final String ACCESS_READ = 'Read';
    private static final String ACCESS_EDIT = 'Edit';
    private static final String ACTION_GRANT = 'Grant';
    private static final String ACTION_REVOKE = 'Revoke';
    private static final String ACTION_ERROR = 'Error';

    private class ShareContext {
        Id accountId;
        Id userId;
        Id opportunityId;
        Id strategicViewId;
        String shareObject;
        String accessLevel;
        ShareContext(
            Id accountId,
            Id userId,
            Id opportunityId,
            Id strategicViewId,
            String shareObject,
            String accessLevel
        ) {
            this.accountId = accountId;
            this.userId = userId;
            this.opportunityId = opportunityId;
            this.strategicViewId = strategicViewId;
            this.shareObject = shareObject;
            this.accessLevel = accessLevel;
        }
    }

    public static void handleAfterInsert(List<AccountTeamMember> newMembers) {
        process(newMembers, false);
    }

    public static void handleAfterDelete(List<AccountTeamMember> oldMembers) {
        process(oldMembers, true);
    }

    private static void process(List<AccountTeamMember> members, Boolean isDelete) {
        if (members == null || members.isEmpty()) {
            return;
        }

        Map<Id, Map<Id, String>> accountToUserAccess = new Map<Id, Map<Id, String>>();
        Set<Id> accountIds = new Set<Id>();
        Set<Id> userIds = new Set<Id>();

        for (AccountTeamMember member : members) {
            if (member.AccountId == null || member.UserId == null) {
                continue;
            }

            accountIds.add(member.AccountId);
            userIds.add(member.UserId);

            if (!accountToUserAccess.containsKey(member.AccountId)) {
                accountToUserAccess.put(member.AccountId, new Map<Id, String>());
            }

            String incomingAccess = normalizeAccess(member.OpportunityAccessLevel);
            String existingAccess = accountToUserAccess.get(member.AccountId).get(member.UserId);
            accountToUserAccess.get(member.AccountId).put(member.UserId, pickHigherAccess(existingAccess, incomingAccess));
        }

        if (accountIds.isEmpty() || userIds.isEmpty()) {
            return;
        }

        Map<Id, List<Id>> accountToOpportunityIds = new Map<Id, List<Id>>();
        Map<Id, Id> opportunityToAccountId = new Map<Id, Id>();
        for (Opportunity opp : [
            SELECT Id, AccountId
            FROM Opportunity
            WHERE AccountId IN :accountIds
        ]) {
            opportunityToAccountId.put(opp.Id, opp.AccountId);
            if (!accountToOpportunityIds.containsKey(opp.AccountId)) {
                accountToOpportunityIds.put(opp.AccountId, new List<Id>());
            }
            accountToOpportunityIds.get(opp.AccountId).add(opp.Id);
        }

        Map<Id, List<Id>> accountToStrategicViewIds = new Map<Id, List<Id>>();
        Map<Id, Id> strategicViewToAccountId = new Map<Id, Id>();
        for (Strategic_View__c sv : [
            SELECT Id, Account__c, Opportunity__r.AccountId
            FROM Strategic_View__c
            WHERE Account__c IN :accountIds OR Opportunity__r.AccountId IN :accountIds
        ]) {
            Id resolvedAccountId = sv.Account__c != null ? sv.Account__c : sv.Opportunity__r.AccountId;
            if (resolvedAccountId == null) {
                continue;
            }

            strategicViewToAccountId.put(sv.Id, resolvedAccountId);
            if (!accountToStrategicViewIds.containsKey(resolvedAccountId)) {
                accountToStrategicViewIds.put(resolvedAccountId, new List<Id>());
            }
            accountToStrategicViewIds.get(resolvedAccountId).add(sv.Id);
        }

        if (isDelete) {
            removeShares(accountToUserAccess, accountToOpportunityIds, opportunityToAccountId, accountToStrategicViewIds, strategicViewToAccountId, userIds);
        } else {
            grantShares(accountToUserAccess, accountToOpportunityIds, accountToStrategicViewIds, userIds);
        }
    }

    private static void grantShares(
        Map<Id, Map<Id, String>> accountToUserAccess,
        Map<Id, List<Id>> accountToOpportunityIds,
        Map<Id, List<Id>> accountToStrategicViewIds,
        Set<Id> userIds
    ) {
        Set<Id> allOpportunityIds = new Set<Id>();
        for (List<Id> ids : accountToOpportunityIds.values()) {
            allOpportunityIds.addAll(ids);
        }

        Set<Id> allStrategicViewIds = new Set<Id>();
        for (List<Id> ids : accountToStrategicViewIds.values()) {
            allStrategicViewIds.addAll(ids);
        }

        Set<String> existingOppShareKeys = new Set<String>();
        if (!allOpportunityIds.isEmpty()) {
            for (OpportunityShare shareRow : [
                SELECT OpportunityId, UserOrGroupId
                FROM OpportunityShare
                WHERE OpportunityId IN :allOpportunityIds
                AND UserOrGroupId IN :userIds
                AND RowCause = :Schema.OpportunityShare.RowCause.Manual
            ]) {
                existingOppShareKeys.add(composeKey(shareRow.OpportunityId, shareRow.UserOrGroupId));
            }
        }

        Set<String> existingSvShareKeys = new Set<String>();
        if (!allStrategicViewIds.isEmpty()) {
            for (Strategic_View__Share shareRow : [
                SELECT ParentId, UserOrGroupId
                FROM Strategic_View__Share
                WHERE ParentId IN :allStrategicViewIds
                AND UserOrGroupId IN :userIds
                AND RowCause = :Schema.Strategic_View__Share.RowCause.Manual
            ]) {
                existingSvShareKeys.add(composeKey(shareRow.ParentId, shareRow.UserOrGroupId));
            }
        }

        List<OpportunityShare> opportunitySharesToInsert = new List<OpportunityShare>();
        List<ShareContext> opportunityContexts = new List<ShareContext>();

        List<Strategic_View__Share> strategicSharesToInsert = new List<Strategic_View__Share>();
        List<ShareContext> strategicContexts = new List<ShareContext>();

        for (Id accountId : accountToUserAccess.keySet()) {
            List<Id> accountOppIds = accountToOpportunityIds.get(accountId);
            List<Id> accountSvIds = accountToStrategicViewIds.get(accountId);
            Map<Id, String> userToAccess = accountToUserAccess.get(accountId);

            for (Id userId : userToAccess.keySet()) {
                String accessLevel = userToAccess.get(userId);

                if (accountOppIds != null) {
                    for (Id oppId : accountOppIds) {
                        String key = composeKey(oppId, userId);
                        if (existingOppShareKeys.contains(key)) {
                            continue;
                        }

                        OpportunityShare shareRow = new OpportunityShare();
                        shareRow.OpportunityId = oppId;
                        shareRow.UserOrGroupId = userId;
                        shareRow.OpportunityAccessLevel = accessLevel;
                        shareRow.RowCause = Schema.OpportunityShare.RowCause.Manual;
                        opportunitySharesToInsert.add(shareRow);

                        opportunityContexts.add(new ShareContext(accountId, userId, oppId, null, 'OpportunityShare', accessLevel));
                        existingOppShareKeys.add(key);
                    }
                }

                if (accountSvIds != null) {
                    for (Id svId : accountSvIds) {
                        String key = composeKey(svId, userId);
                        if (existingSvShareKeys.contains(key)) {
                            continue;
                        }

                        Strategic_View__Share shareRow = new Strategic_View__Share();
                        shareRow.ParentId = svId;
                        shareRow.UserOrGroupId = userId;
                        shareRow.AccessLevel = accessLevel;
                        shareRow.RowCause = Schema.Strategic_View__Share.RowCause.Manual;
                        strategicSharesToInsert.add(shareRow);

                        strategicContexts.add(new ShareContext(accountId, userId, null, svId, 'Strategic_View__Share', accessLevel));
                        existingSvShareKeys.add(key);
                    }
                }
            }
        }

        List<Strategic_View_Access_Audit__c> auditRows = new List<Strategic_View_Access_Audit__c>();

        if (!opportunitySharesToInsert.isEmpty()) {
            Database.SaveResult[] saveResults = Database.insert(opportunitySharesToInsert, false);
            appendSaveAuditRows(saveResults, opportunityContexts, ACTION_GRANT, auditRows);
        }

        if (!strategicSharesToInsert.isEmpty()) {
            Database.SaveResult[] saveResults = Database.insert(strategicSharesToInsert, false);
            appendSaveAuditRows(saveResults, strategicContexts, ACTION_GRANT, auditRows);
        }

        if (!auditRows.isEmpty()) {
            insert auditRows;
        }
    }

    private static void removeShares(
        Map<Id, Map<Id, String>> accountToUserAccess,
        Map<Id, List<Id>> accountToOpportunityIds,
        Map<Id, Id> opportunityToAccountId,
        Map<Id, List<Id>> accountToStrategicViewIds,
        Map<Id, Id> strategicViewToAccountId,
        Set<Id> userIds
    ) {
        Set<Id> allOpportunityIds = new Set<Id>();
        for (List<Id> ids : accountToOpportunityIds.values()) {
            allOpportunityIds.addAll(ids);
        }

        Set<Id> allStrategicViewIds = new Set<Id>();
        for (List<Id> ids : accountToStrategicViewIds.values()) {
            allStrategicViewIds.addAll(ids);
        }

        List<OpportunityShare> opportunitySharesToDelete = new List<OpportunityShare>();
        List<ShareContext> opportunityContexts = new List<ShareContext>();

        if (!allOpportunityIds.isEmpty()) {
            for (OpportunityShare shareRow : [
                SELECT Id, OpportunityId, UserOrGroupId, OpportunityAccessLevel
                FROM OpportunityShare
                WHERE OpportunityId IN :allOpportunityIds
                AND UserOrGroupId IN :userIds
                AND RowCause = :Schema.OpportunityShare.RowCause.Manual
            ]) {
                Id accountId = opportunityToAccountId.get(shareRow.OpportunityId);
                if (accountId == null || !accountToUserAccess.containsKey(accountId)) {
                    continue;
                }
                if (!accountToUserAccess.get(accountId).containsKey(shareRow.UserOrGroupId)) {
                    continue;
                }

                opportunitySharesToDelete.add(shareRow);
                opportunityContexts.add(new ShareContext(
                    accountId,
                    shareRow.UserOrGroupId,
                    shareRow.OpportunityId,
                    null,
                    'OpportunityShare',
                    shareRow.OpportunityAccessLevel
                ));
            }
        }

        List<Strategic_View__Share> strategicSharesToDelete = new List<Strategic_View__Share>();
        List<ShareContext> strategicContexts = new List<ShareContext>();

        if (!allStrategicViewIds.isEmpty()) {
            for (Strategic_View__Share shareRow : [
                SELECT Id, ParentId, UserOrGroupId, AccessLevel
                FROM Strategic_View__Share
                WHERE ParentId IN :allStrategicViewIds
                AND UserOrGroupId IN :userIds
                AND RowCause = :Schema.Strategic_View__Share.RowCause.Manual
            ]) {
                Id accountId = strategicViewToAccountId.get(shareRow.ParentId);
                if (accountId == null || !accountToUserAccess.containsKey(accountId)) {
                    continue;
                }
                if (!accountToUserAccess.get(accountId).containsKey(shareRow.UserOrGroupId)) {
                    continue;
                }

                strategicSharesToDelete.add(shareRow);
                strategicContexts.add(new ShareContext(
                    accountId,
                    shareRow.UserOrGroupId,
                    null,
                    shareRow.ParentId,
                    'Strategic_View__Share',
                    shareRow.AccessLevel
                ));
            }
        }

        List<Strategic_View_Access_Audit__c> auditRows = new List<Strategic_View_Access_Audit__c>();

        if (!opportunitySharesToDelete.isEmpty()) {
            Database.DeleteResult[] deleteResults = Database.delete(opportunitySharesToDelete, false);
            appendDeleteAuditRows(deleteResults, opportunityContexts, ACTION_REVOKE, auditRows);
        }

        if (!strategicSharesToDelete.isEmpty()) {
            Database.DeleteResult[] deleteResults = Database.delete(strategicSharesToDelete, false);
            appendDeleteAuditRows(deleteResults, strategicContexts, ACTION_REVOKE, auditRows);
        }

        if (!auditRows.isEmpty()) {
            insert auditRows;
        }
    }

    private static void appendSaveAuditRows(
        Database.SaveResult[] saveResults,
        List<ShareContext> contexts,
        String action,
        List<Strategic_View_Access_Audit__c> outRows
    ) {
        for (Integer i = 0; i < saveResults.size(); i++) {
            Database.SaveResult sr = saveResults[i];
            ShareContext ctx = contexts[i];

            String recordAction = sr.isSuccess() ? action : ACTION_ERROR;
            String shareRecordId = sr.isSuccess() ? String.valueOf(sr.getId()) : null;
            String details = null;
            if (!sr.isSuccess() && !sr.getErrors().isEmpty()) {
                details = sr.getErrors()[0].getStatusCode() + ': ' + sr.getErrors()[0].getMessage();
            }

            outRows.add(buildAuditRow(recordAction, ctx, shareRecordId, details));
        }
    }

    private static void appendDeleteAuditRows(
        Database.DeleteResult[] deleteResults,
        List<ShareContext> contexts,
        String action,
        List<Strategic_View_Access_Audit__c> outRows
    ) {
        for (Integer i = 0; i < deleteResults.size(); i++) {
            Database.DeleteResult dr = deleteResults[i];
            ShareContext ctx = contexts[i];

            String recordAction = dr.isSuccess() ? action : ACTION_ERROR;
            String shareRecordId = dr.isSuccess() ? String.valueOf(dr.getId()) : null;
            String details = null;
            if (!dr.isSuccess() && !dr.getErrors().isEmpty()) {
                details = dr.getErrors()[0].getStatusCode() + ': ' + dr.getErrors()[0].getMessage();
            }

            outRows.add(buildAuditRow(recordAction, ctx, shareRecordId, details));
        }
    }

    private static Strategic_View_Access_Audit__c buildAuditRow(
        String action,
        ShareContext ctx,
        String shareRecordId,
        String details
    ) {
        Strategic_View_Access_Audit__c audit = new Strategic_View_Access_Audit__c();
        audit.Action__c = action;
        audit.Team_Member_User__c = ctx.userId;
        audit.Account__c = ctx.accountId;
        audit.Opportunity__c = ctx.opportunityId;
        audit.Strategic_View__c = ctx.strategicViewId;
        audit.Access_Level__c = ctx.accessLevel;
        audit.Share_Object__c = ctx.shareObject;
        audit.Share_Record_Id__c = shareRecordId;
        audit.Details__c = details;
        return audit;
    }

    private static String normalizeAccess(String rawAccess) {
        return rawAccess == ACCESS_EDIT ? ACCESS_EDIT : ACCESS_READ;
    }

    private static String pickHigherAccess(String existingAccess, String incomingAccess) {
        if (existingAccess == ACCESS_EDIT || incomingAccess == ACCESS_EDIT) {
            return ACCESS_EDIT;
        }
        return ACCESS_READ;
    }

    private static String composeKey(Id recordId, Id userId) {
        return String.valueOf(recordId) + ':' + String.valueOf(userId);
    }
}