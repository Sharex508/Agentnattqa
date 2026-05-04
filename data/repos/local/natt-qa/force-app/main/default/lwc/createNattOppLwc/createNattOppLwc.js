import { LightningElement, api, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { NavigationMixin } from 'lightning/navigation';

import getAddresses from '@salesforce/apex/AccountDetailsBillingShippingController.getRelatedAddresses';
import getAccountDetails from '@salesforce/apex/AccountDetailsBillingShippingController.getAccountInfo';

import getProducts from '@salesforce/apex/NattAddProductsController.getNattUnitsPricebookEntriesExtended';
import validateEndCustomer from '@salesforce/apex/NattAddProductsController.validateEndCustomer';
import createOppWithProducts from '@salesforce/apex/NattAddProductsController.createOpportunityWithProducts';

export default class CreateNattOppLwc extends NavigationMixin(LightningElement) {
  @api recordId;
  @api recordTypeId;
  @api recordTypeName;

  @track hasAccess = true;
  @track isLoading = false;

  qtyByPbe = {};
  priceByPbe = {};


  // Steps
  @track currentStep = 1;
  get step1Class() { return this.currentStep === 1 ? 'slds-show' : 'slds-hide'; }
  get step2Class() { return this.currentStep === 2 ? 'slds-show' : 'slds-hide'; }
  get step3Class() { return this.currentStep === 3 ? 'slds-show' : 'slds-hide'; }
  get step4Class() { return this.currentStep === 4 ? 'slds-show' : 'slds-hide'; }
  // Screen 1 draft
  @track opportunity = {};
  @track oppDraft = {};

  @track billingAddress = '';
  @track shippingAddress = '';
  @track billToAddressOptions = [];
  @track unitShipToAddressOptions = [];

  // End customer validation state
  endCustomerId;
  endCustomerDealerId;
  ctmCheck = false;

  // Screen 2
  @track products = [];
  @track filteredProducts = [];
  @track searchKey = '';
  @track selectedPbeIds = [];

  selectedPbeSet = new Set();
  selectedRowMap = new Map();

  MAX_PRODUCTS = 1;
  @track showMaxLimitError = false;


  // Screen 3
  @track selectedProductsForQty = [];
  @track draftValues = [];

  //Screen 4

  @track requestedShipDate;
  @track requestedQuantity;
  @track requestedShipDateName = '';
  @track quantityMismatchError = false;
  currencyLabel = 'USD - U.S. Dollar';
  currencyIsoCode = 'USD';

  @track requestedShipDates = [];
  @track screen4Error = '';

  @track selectedBillingAddressDisplay = '';
  @track selectedShippingAddressDisplay = '';

  get isNotCTM() {
    return this.recordTypeName === 'MX Units'
  }
  get isNattUnitORDirectSales() {
    return this.recordTypeName === 'Units' || this.recordTypeName === 'NATT Direct Sales'
  }


  // Extra columns requested (these were missing earlier because Apex didn’t return them) [1](https://outlook.office365.com/owa/?ItemID=AAMkAGNmODRjNGM0LTc3YWUtNGRjMy1hMTgyLWUxYmRlZjEyNzY1MwBGAAAAAAAb%2fpYpjbHfSIGm2wpzhw4FBwCNAFg0c%2fbYR4sbDiIS%2fPhJAAAAAAEMAACNAFg0c%2fbYR4sbDiIS%2fPhJAAH%2bnN0UAAA%3d&exvsurl=1&viewmodel=ReadMessageItem)
  columns = [
    { label: 'Product Name', fieldName: 'productName', type: 'text', initialWidth: 270 },
    { label: 'List Price', fieldName: 'unitPrice', type: 'currency', initialWidth: 110, cellAttributes: { alignment: 'left' } },
    { label: 'Product Family', fieldName: 'family', type: 'text', initialWidth: 130 }

  ];

  qtyColumns = [
    { label: 'Product Name', fieldName: 'productName', type: 'text' },
    { label: 'Product Code', fieldName: 'productCode', type: 'text' },
    { label: 'List Price', fieldName: 'unitPrice', type: 'currency' },
    { label: 'Quantity', fieldName: 'quantity', type: 'number', editable: true },
    { label: 'Sales Price', fieldName: 'salesPrice', type: 'currency', editable: true }
  ];


  get isStep2NextDisabled() {
    return (
      !this.selectedPbeIds ||
      this.selectedPbeIds.length === 0 ||
      this.selectedPbeIds.length > this.MAX_PRODUCTS
    );
  }


  connectedCallback() {
    this.opportunity.StageName = 'Prospecting';

    if (!this.recordId) return;

    getAccountDetails({ accountId: this.recordId })
      .then(account => {
        const rt = account.RecordType?.Name;

        if (rt === 'Dealer') {
          this.opportunity = { ...this.opportunity, AccountId: account.Id };
          this.fetchRelatedAddresses(account.Id);
        } else if (rt === 'Customer') {
          const dealerId = account.NATT_Dealership__c;
          this.opportunity = {
            ...this.opportunity,
            AccountId: dealerId,
            NATT_End_Customer__c: account.Id
          };
          this.endCustomerId = account.Id;
          this.fetchRelatedAddresses(dealerId);
        } else {
          this.opportunity = { ...this.opportunity, AccountId: this.recordId };
          this.fetchRelatedAddresses(this.recordId);
        }
      })
      .catch(e => {
        // eslint-disable-next-line no-console
        console.error(e);
        this.toast('Error', 'Failed to load account info', 'error');
      });
  }

  renderedCallback() {

    const acc = this.template.querySelector('lightning-input-field[data-field="AccountId"]');
    if (acc && this.opportunity?.AccountId && !acc.value) acc.value = this.opportunity.AccountId;

    const ec = this.template.querySelector('lightning-input-field[data-field="NATT_End_Customer__c"]');
    if (ec && this.opportunity?.NATT_End_Customer__c && !ec.value) ec.value = this.opportunity.NATT_End_Customer__c;
  }

  // -------- Screen 1 handlers --------
  handleInputChange(event) {
    const field = event.target.dataset.field;
    const value = event.detail?.value ?? event.target.value;

    if (field === 'NATT_Stock__c') {
      const checked = typeof event.target.checked !== 'undefined'
        ? event.target.checked
        : !!value;
      this.opportunity = { ...this.opportunity, [field]: checked };
    } else {
      this.opportunity = { ...this.opportunity, [field]: value };
    }
  }

  async HandleCreateOpp() {

    if (!this.validateScreen1()) {
      this.toast('Error', 'Please fill all required fields.', 'error');
      return;
    }


    this.syncOpportunityFromUI();

    const stock = !!this.opportunity.NATT_Stock__c;
    const endCustomer = this.opportunity.NATT_End_Customer__c;
    const billing = this.opportunity.NATT_Billing_Address__c;
    const shipping = this.opportunity.NATT_Shipping_Address__c;

    if (stock && endCustomer) {
      this.toast(
        'Error',
        'You can select either Stock or End Customer, not both.',
        'error'
      );
      return;
    }


    if (!stock && !endCustomer) {
      this.toast('Error', 'Please provide either Stock or End Customer.', 'error');
      return;
    }

    if (!billing || !shipping) {
      this.toast('Error', 'Both Shipping Address and Billing Address are required.', 'error');
      return;
    }


    if (endCustomer && this.opportunity.AccountId) {
      this.isLoading = true;
      try {
        const res = await validateEndCustomer({
          oppAccountId: this.opportunity.AccountId,
          endCustomerId: endCustomer
        });

        if (!res?.ok) {
          this.toast('Error', res?.message || 'Invalid End Customer.', 'error');
          return;
        }
      } catch (e) {
        this.toast(
          'Error',
          e?.body?.message || e?.message || 'Unable to validate End Customer.',
          'error'
        );
        return;
      } finally {
        this.isLoading = false;
      }
    }


    this.isLoading = true;
    try {
      const oppDraftJson = JSON.stringify(this.opportunity);

      // Empty arrays because Screen‑1 create has no products
      const itemsJson = JSON.stringify([]);
      const requestedShipDateJson = JSON.stringify([]);

      const oppId = await createOppWithProducts({
        oppDraftJson,
        recordTypeId: this.recordTypeId,
        itemsJson,
        requestedShipDateJson
      });

      this.toast('Success', 'Opportunity created successfully.', 'success');


      this[NavigationMixin.Navigate]({
        type: 'standard__recordPage',
        attributes: {
          recordId: oppId,
          objectApiName: 'Opportunity',
          actionName: 'view'
        }
      });

    } catch (e) {
      this.toast(
        'Error',
        e?.body?.message || e?.message || 'Failed to create Opportunity',
        'error'
      );
    } finally {
      this.isLoading = false;
    }
  }

  async handleAccountChange(event) {
    const selectedAccountId = event.target.value;

    // reset old values
    this.billingAddress = '';
    this.shippingAddress = '';
    this.billToAddressOptions = [];
    this.unitShipToAddressOptions = [];

    this.opportunity.NATT_Billing_Address__c = null;
    this.opportunity.NATT_Shipping_Address__c = null;
    this.opportunity.NATT_End_Customer__c = null;

    if (!selectedAccountId) return;

    try {
      const account = await getAccountDetails({ accountId: selectedAccountId });
      const recordType = account.RecordType?.Name;

      if (recordType === 'Dealer') {
        this.opportunity.AccountId = account.Id;
        this.fetchRelatedAddresses(account.Id);

      } else if (recordType === 'Customer') {
        const dealerId = account.NATT_Dealership__c;

        this.opportunity.AccountId = dealerId;
        this.opportunity.NATT_End_Customer__c = account.Id;

        this.fetchRelatedAddresses(dealerId);
      }
    } catch (e) {
      console.error(e);
      this.showToast('Error', 'Failed to load account info', 'error');
    }
  }

  handleEndCustomerChange(event) {
    const value = event.detail?.value ?? event.target.value;
    this.opportunity = { ...this.opportunity, NATT_End_Customer__c: value };
    this.endCustomerId = value;
  }

  handleBillingChange(event) {
    this.billingAddress = event.detail.value;
    console.log('this.billingAddress-' + this.billingAddress);
    this.opportunity = { ...this.opportunity, NATT_Billing_Address__c: this.billingAddress };
    this.updateSelectedBillingAddress(this.billingAddress);
  }

  handleShippingChange(event) {
    this.shippingAddress = event.detail.value;
    this.opportunity = { ...this.opportunity, NATT_Shipping_Address__c: this.shippingAddress };
    this.updateSelectedShippingAddress(this.shippingAddress);
  }

  fetchRelatedAddresses(accountId) {
    getAddresses({ accountId })
      .then(addresses => {
        this.billToAddressOptions = [
          { label: 'Select an option', value: '' },
          ...addresses
            .filter(a => a.NATT_Type__c === 'Billing')
            .map(a => ({
              label: a.Name,
              value: a.Id,
              street: this.getFullStreet(a),
              city: a.NATT_City__c,
              state: a.NATT_State_Province__c,
              postalCode: a.NATT_Zip_Postal_Code__c,
              country: a.NATT_Country__c
            }))
        ];

        if (this.recordTypeName === 'MX Units') {
          this.unitShipToAddressOptions = [
            { label: 'Select an option', value: '' },
            ...addresses.map(a => ({
              label: a.NATT_Type__c ? `${a.Name} (${a.NATT_Type__c})` : a.Name,
              value: a.Id,
              street: this.getFullStreet(a),
              city: a.NATT_City__c,
              state: a.NATT_State_Province__c,
              postalCode: a.NATT_Zip_Postal_Code__c,
              country: a.NATT_Country__c
            }))
          ];
        } else {
          this.unitShipToAddressOptions = [
            { label: 'Select an option', value: '' },
            ...addresses
              .filter(a => a.NATT_Type__c === 'Units Ship To')
              .map(a => ({
                label: a.Name,
                value: a.Id, 
                street: this.getFullStreet(a),
                city: a.NATT_City__c,
                state: a.NATT_State_Province__c,
                postalCode: a.NATT_Zip_Postal_Code__c,
                country: a.NATT_Country__c
              }))
          ];
        }

        // defaults
        if (this.billToAddressOptions.length > 1) {
          this.billingAddress = this.billToAddressOptions[1].value;
          console.log('this.billingAddressdefault-' + this.billingAddress);
          this.opportunity = { ...this.opportunity, NATT_Billing_Address__c: this.billingAddress };
          this.updateSelectedBillingAddress(this.billingAddress);
        }
        if (this.unitShipToAddressOptions.length > 1) {
          this.shippingAddress = this.unitShipToAddressOptions[1].value;
          this.opportunity = { ...this.opportunity, NATT_Shipping_Address__c: this.shippingAddress };
          this.updateSelectedShippingAddress(this.shippingAddress);
        }
      })
      .catch(e => {
        // eslint-disable-next-line no-console
        console.error(e);
        this.toast('Error', 'Failed to fetch related addresses', 'error');
      });
  }

  // sync latest UI values
  syncOpportunityFromUI() {
    const nodes = this.template.querySelectorAll('[data-field]');
    const temp = { ...this.opportunity };

    nodes.forEach(el => {
      const f = el.dataset.field;
      if (!f) return;

      if (f === 'NATT_Stock__c' && typeof el.checked !== 'undefined') {
        temp[f] = el.checked;
      } else {
        temp[f] = el.value;
      }
    });

    temp.NATT_Billing_Address__c = this.billingAddress || temp.NATT_Billing_Address__c;
    temp.NATT_Shipping_Address__c = this.shippingAddress || temp.NATT_Shipping_Address__c;

    this.opportunity = temp;
  }

  validateScreen1() {
    let ok = true;

    // Validate all lightning-input-field on screen 1
    const inputFields = this.template.querySelectorAll(
      `${this.step1Class === 'slds-show' ? '' : ''} lightning-input-field`
    );

    inputFields.forEach(f => {

      if (!f.reportValidity()) ok = false;
    });

    // Validate comboboxes
    const combos = this.template.querySelectorAll('lightning-combobox');
    combos.forEach(c => {
      if (!c.reportValidity()) ok = false;
    });

    return ok;
  }

  async handleNextFromStep1() {

    if (!this.validateScreen1()) {
      this.toast('Error', 'Please fill all required fields.', 'error');
      return;
    }

    this.syncOpportunityFromUI();

    const stock = !!this.opportunity.NATT_Stock__c;
    const endCustomer = this.opportunity.NATT_End_Customer__c;
    const billing = this.opportunity.NATT_Billing_Address__c;
    const shipping = this.opportunity.NATT_Shipping_Address__c;

    if (stock && endCustomer) {
      this.toast(
        'Error',
        'You can select either Stock or End Customer, not both.',
        'error'
      );
      return;
    }


    if (!stock && !endCustomer) {
      this.toast('Error', 'Please provide either Stock or End Customer.', 'error');
      return;
    }
    if (!billing || !shipping) {
      this.toast('Error', 'Both Shipping Address and Billing Address are required.', 'error');
      return;
    }

    if (endCustomer && this.opportunity.AccountId) {
      this.isLoading = true;
      try {
        const res = await validateEndCustomer({
          oppAccountId: this.opportunity.AccountId,
          endCustomerId: endCustomer
        });
        if (!res?.ok) {
          this.toast('Error', res?.message || 'Invalid End Customer.', 'error');
          return;
        }
      } catch (e) {
        this.toast('Error', e?.body?.message || e?.message || 'Unable to validate End Customer.', 'error');
        return;
      } finally {
        this.isLoading = false;
      }
    }

    this.oppDraft = { ...this.opportunity };
    await this.loadProducts();
    this.currentStep = 2;
  }

  // -------- Screen 2 --------
  async loadProducts() {
    this.isLoading = true;
    try {
      const rows = await getProducts();
      this.products = (rows || []).map(r => ({ ...r, pricebookEntryId: r.pricebookEntryId }));
      this.filteredProducts = this.products;
      this.recomputeSelectedIds();
    } catch (e) {
      this.toast('Error', e?.body?.message || e?.message || 'Failed to load products', 'error');
    } finally {
      this.isLoading = false;
    }
  }

  handleSearchChange(event) {
    this.searchKey = (event.target.value || '').toLowerCase();
    this.filteredProducts = this.products.filter(r =>
      (r.productName || '').toLowerCase().includes(this.searchKey) ||
      (r.productCode || '').toLowerCase().includes(this.searchKey) ||
      (r.description || '').toLowerCase().includes(this.searchKey) ||
      (r.family || '').toLowerCase().includes(this.searchKey)
    );
    this.recomputeSelectedIds();
  }

  handleRowSelection(event) {
    const dt = event.target;
    const selectedRows = event.detail.selectedRows || [];


    const selectedIdsInView = new Set(selectedRows.map(r => r.pricebookEntryId));


    const visibleIds = new Set(this.filteredProducts.map(r => r.pricebookEntryId));


    const nextSelected = new Set(this.selectedPbeSet);


    selectedRows.forEach(r => {
      nextSelected.add(r.pricebookEntryId);
      this.selectedRowMap.set(r.pricebookEntryId, r);
    });


    visibleIds.forEach(id => {
      if (nextSelected.has(id) && !selectedIdsInView.has(id)) {
        nextSelected.delete(id);
        this.selectedRowMap.delete(id);
      }
    });


    if (nextSelected.size > this.MAX_PRODUCTS) {
      this.showMaxLimitError = true;


      dt.selectedRows = [...this.selectedPbeSet];
      return;
    }

    this.showMaxLimitError = false;
    this.selectedPbeSet = nextSelected;
    this.selectedPbeIds = [...nextSelected];
  }


  recomputeSelectedIds() {
    this.selectedPbeIds = Array.from(this.selectedPbeSet);
  }

  handleBackToStep1() {
    this.currentStep = 1;
  }

  handleNextToStep3() {
    this.selectedProductsForQty = this.selectedPbeIds.map((id, index) => {
      const r = this.selectedRowMap.get(id) || this.products.find(p => p.pricebookEntryId === id);


      const savedQty = (this.qtyByPbe[id] !== undefined) ? this.qtyByPbe[id] : 0;
      const savedPrice = (this.priceByPbe[id] !== undefined) ? this.priceByPbe[id] : 0;

      return {
        rowNo: index + 1,
        pricebookEntryId: id,
        productName: r?.productName,
        productCode: r?.productCode,
        unitPrice: r?.unitPrice,
        quantity: savedQty,
        salesPrice: savedPrice
      };
    });

    this.currentStep = 3;
  }

  // -------- Screen 3 --------
  handleBackToStep2() {
    this.currentStep = 2;
    this.recomputeSelectedIds();
  }

  handleRowInputChange(event) {
    const id = event.target.dataset.id;
    const field = event.target.dataset.field;
    const raw = event.target.value;


    if (field === 'quantity') {
      this.qtyByPbe[id] = raw === '' ? '' : Number(raw);
    }
    if (field === 'salesPrice') {
      this.priceByPbe[id] = raw === '' ? '' : Number(raw);
    }


    const idx = this.selectedProductsForQty.findIndex(r => r.pricebookEntryId === id);
    if (idx >= 0) {
      const updated = { ...this.selectedProductsForQty[idx] };
      if (field === 'quantity') updated.quantity = this.qtyByPbe[id];
      if (field === 'salesPrice') updated.salesPrice = this.priceByPbe[id];

      this.selectedProductsForQty.splice(idx, 1, updated);
      this.selectedProductsForQty = [...this.selectedProductsForQty];
    }
  }

  handleRemoveRow(event) {
    const id = event.currentTarget.dataset.id;


    this.selectedProductsForQty = this.selectedProductsForQty
      .filter(r => r.pricebookEntryId !== id)
      .map((r, i) => ({ ...r, rowNo: i + 1 }));


    this.selectedPbeSet.delete(id);
    this.selectedRowMap.delete(id);
    this.selectedPbeIds = Array.from(this.selectedPbeSet);


    delete this.qtyByPbe[id];
    delete this.priceByPbe[id];
  }

  validateScreen3() {
    let ok = true;

    const inputs = this.template.querySelectorAll('section.slds-show lightning-input');
    inputs.forEach(inp => {
      if (!inp.reportValidity()) ok = false;
    });


    this.selectedProductsForQty.forEach(r => {
      const qty = Number(r.quantity);
      const sp = Number(r.salesPrice);

      if (!qty || qty <= 0) ok = false;
      if (!sp || sp <= 0) ok = false;
    });

    return ok;
  }

  handleQtySave(event) {
    const updates = event.detail.draftValues || [];
    updates.forEach(u => {
      const id = u.pricebookEntryId;
      const idx = this.selectedProductsForQty.findIndex(r => r.pricebookEntryId === id);
      if (idx >= 0) {
        this.selectedProductsForQty[idx] = { ...this.selectedProductsForQty[idx], ...u };
      }
    });
    this.draftValues = [];
  }



  get isStep3NextDisabled() {
    return !this.selectedProductsForQty || this.selectedProductsForQty.length === 0;
  }




  async handleFinalCreate() {

    if (this.isLoading) {
      return;
    }
    this.isLoading = true;

    try {

      if (!this.validateScreen4()) {
        this.toast('Error', this.screen4Error || 'Please fill Requested Ship Date details.', 'error');
        return;
      }

      const totalQty = this.getTotalProductQuantity();


      const requestedTotal = (this.requestedShipDates || []).reduce(
        (sum, r) => sum + Number(r.requestedQuantity || 0),
        0
      );



      if (requestedTotal !== totalQty) {
        const diff = totalQty - requestedTotal;

        this.toast(
          'Error',
          `Sum of Requested Quantities (${requestedTotal}) must match total product quantity (${totalQty}). Difference: ${diff}.`,
          'error'
        );
        return;
      }


      //this.isLoading = true;

      const items = this.selectedProductsForQty.map(p => ({
        pricebookEntryId: p.pricebookEntryId,
        quantity: Number(p.quantity),
        salesPrice: Number(p.salesPrice)
      }));

      const oppDraftJson = JSON.stringify(this.oppDraft);
      const itemsJson = JSON.stringify(items);


      const requestedShipDateJson = JSON.stringify(
        (this.requestedShipDates || []).map(r => ({
          requestedShipDate: r.requestedShipDate,
          requestedQuantity: Number(r.requestedQuantity || 0)
        }))
      );


      const oppId = await createOppWithProducts({
        oppDraftJson,
        recordTypeId: this.recordTypeId,
        itemsJson,
        requestedShipDateJson
      });

      this.toast('Success', 'Opportunity created successfully.', 'success');

      this[NavigationMixin.Navigate]({
        type: 'standard__recordPage',
        attributes: {
          recordId: oppId,
          objectApiName: 'Opportunity',
          actionName: 'view'
        }
      });

    } catch (e) {
      this.toast('Error', e?.body?.message || e?.message || 'Failed to create Opportunity', 'error');
    } finally {
      this.isLoading = false;
    }
  }

  toast(title, message, variant) {
    this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
  }
  //Screen 4

  handleNextToStep4() {
    if (!this.validateScreen3()) {
      this.toast('Error', 'Please enter valid Sales Price and Quantity.', 'error');
      return;
    }


    if (!this.requestedShipDates || this.requestedShipDates.length === 0) {
      this.requestedShipDates = [this.createRequestedShipRow(1)];
    }

    this.screen4Error = '';
    this.currentStep = 4;
  }

  createRequestedShipRow(rowNo) {
    return {
      rowKey: `${Date.now()}-${Math.random()}`,  // unique key for LWC rendering
      rowNo: rowNo,
      requestedShipDate: '',
      requestedQuantity: null,
      currencyIsoCode: this.currencyIsoCode,
      currencyLabel: this.currencyLabel
    };
  }


  handleAddRequestedShipRow() {
    const nextRowNo = (this.requestedShipDates?.length || 0) + 1;
    this.requestedShipDates = [
      ...(this.requestedShipDates || []),
      this.createRequestedShipRow(nextRowNo)
    ];
    this.screen4Error = '';
  }

  handleRequestedShipRowChange(event) {
    const idx = Number(event.target.dataset.index);
    const field = event.target.dataset.field;
    const value = event.target.value;

    const rows = [...this.requestedShipDates];
    rows[idx] = { ...rows[idx], [field]: field === 'requestedQuantity' ? Number(value) : value };
    this.requestedShipDates = rows;
    this.screen4Error = '';
  }


  handleRemoveRequestedShipRow(event) {
    const idx = Number(event.currentTarget.dataset.index);

    this.requestedShipDates = this.requestedShipDates
      .filter((_, i) => i !== idx)
      .map((r, i) => ({ ...r, rowNo: i + 1 }));


    if (this.requestedShipDates.length === 0) {
      this.requestedShipDates = [this.createRequestedShipRow(1)];
    }

    this.screen4Error = '';
  }

  validateScreen4() {
    if (!this.requestedShipDates || this.requestedShipDates.length === 0) {
      this.screen4Error = 'Please add at least one Requested Ship Date.';
      return false;
    }

    for (const r of this.requestedShipDates) {
      if (!r.requestedShipDate) {
        this.screen4Error = 'Requested Ship Date is required in all rows.';
        return false;
      }
      if (!r.requestedQuantity || Number(r.requestedQuantity) <= 0) {
        this.screen4Error = 'Requested Quantity must be greater than 0 in all rows.';
        return false;
      }
    }

    this.screen4Error = '';
    return true;
  }




  getTotalProductQuantity() {
    return this.selectedProductsForQty.reduce(
      (sum, r) => sum + Number(r.quantity || 0),
      0
    );
  }


  handleRequestedShipDateChange(event) {
    this.requestedShipDate = event.target.value;
  }

  handleRequestedQuantityChange(event) {
    this.requestedQuantity = Number(event.target.value);
  }

  handleShipDateNameChange(event) {
    this.requestedShipDateName = event.target.value;
  }


  handleBackToStep3() {

    this.quantityMismatchError = false;

    // navigate back
    this.currentStep = 3;
  }

  updateSelectedBillingAddress(value) {
    const selected = this.billToAddressOptions.find(opt => opt.value === value);

    if (!selected) {
      this.selectedBillingAddressDisplay = '';
      return;
    }

    this.selectedBillingAddressDisplay = [
      selected.street,
      selected.city,
      selected.state,
      selected.postalCode,
      selected.country
    ]
      .filter(val => val)   // remove null/empty
      .join(', ');          // add comma only when needed
  }

  updateSelectedShippingAddress(value) {
    const selected = this.unitShipToAddressOptions.find(opt => opt.value === value);

    if (!selected) {
      this.selectedShippingAddressDisplay = '';
      return;
    }

    this.selectedShippingAddressDisplay = [
      selected.street,
      selected.city,
      selected.state,
      selected.postalCode,
      selected.country
    ]
      .filter(val => val)
      .join(', ');
  }
  getFullStreet(address) {
    let fullStreet = '';
    if (address.NATT_Street__c) fullStreet += address.NATT_Street__c;
    if (address.NATT_Street_2__c) fullStreet += ' ' + address.NATT_Street_2__c;
    if (address.NATT_Street_3__c) fullStreet += ' ' + address.NATT_Street_3__c;
    if (address.NATT_Street_4__c) fullStreet += ' ' + address.NATT_Street_4__c;
    return fullStreet.trim();
  }
}