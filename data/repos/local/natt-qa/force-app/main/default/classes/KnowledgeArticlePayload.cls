/********************************************************************************************************
* @author         (LTM)
* @description    This is a payload helper.
* @date           03/26/2026 [MM/DD/YYYY]
* 
* Modification Log:
* -------------------------------------------------------------------------------------------------------
* Developer                Date                   Modification ID      Description
* -------------------------------------------------------------------------------------------------------
* LTM               03/26/2026                                  		Initial version
*********************************************************************************************************/
public class KnowledgeArticlePayload {
    //Article
    /*
      public String articleDocNumber;
      public String articleDepartment;
      public String articleContentType;
	  
     */
    public String articleContentType;
    public String articleId;
    public String articleDescription; 
    public String articleAuthor; 
    public String eventType;    
    public String articleTitle;
    public String articleSummary;    
    public String articleLanguage;       
    public Date articleExpirationDate;
    public Datetime articleLastPublishedDate;
    public boolean articleMinorChanges;
    
	// Below fields added
	public String SearchKeyMetaTags;
    //public String Message;
    public String articleRegion;
    public String articleInternalNotes;
    public String articleProduct;
    public String articleModelName;
    public String articleOptions;
    public String articleManualType;
    public boolean IsMinorChanges;
    //File
    public Id fileContentVersionId;
    public String fileName;
    public String fileType;
    public String fileExtension;
    public Integer fileContentSize;
    public String documentLink;
    
       
}