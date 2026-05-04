/********************************************************************************************************
* @author         (LTM)
* @description    This is a trigger to send payload to License protal.
* @date           03/26/2026 [MM/DD/YYYY]
* 
* Modification Log:
* -------------------------------------------------------------------------------------------------------
* Developer                Date                   Modification ID      Description
* -------------------------------------------------------------------------------------------------------
* LTM               03/26/2026                                  		Initial version
*********************************************************************************************************/
trigger KnowledgeArticleTrigger on Knowledge__kav (before insert,  after update) 
{
    KnowledgeArticleTriggerHandler.run(Trigger.operationType, Trigger.new);
}