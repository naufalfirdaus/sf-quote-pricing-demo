import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getPricingSummary from '@salesforce/apex/QuotePricingController.getPricingSummary';
import LABEL_TITLE from '@salesforce/label/c.QuotePricing_Title';
import LABEL_REFRESH from '@salesforce/label/c.QuotePricing_Refresh';
import LABEL_LOADING from '@salesforce/label/c.QuotePricing_Loading';
import LABEL_ERRORTITLE from '@salesforce/label/c.QuotePricing_ErrorTitle';
import LABEL_EMPTY from '@salesforce/label/c.QuotePricing_Empty';
import LABEL_COLPRODUCT from '@salesforce/label/c.QuotePricing_ColProduct';
import LABEL_COLQUANTITY from '@salesforce/label/c.QuotePricing_ColQuantity';
import LABEL_COLLISTPRICE from '@salesforce/label/c.QuotePricing_ColListPrice';
import LABEL_COLDISCOUNT from '@salesforce/label/c.QuotePricing_ColDiscount';
import LABEL_COLNETPRICE from '@salesforce/label/c.QuotePricing_ColNetPrice';
import LABEL_TOTALLIST from '@salesforce/label/c.QuotePricing_TotalList';
import LABEL_TOTALNET from '@salesforce/label/c.QuotePricing_TotalNet';
import LABEL_AVGDISCOUNT from '@salesforce/label/c.QuotePricing_AvgDiscount';
import LABEL_APPROVALLEVEL from '@salesforce/label/c.QuotePricing_ApprovalLevel';
import LABEL_STATUS from '@salesforce/label/c.QuotePricing_Status';
import LABEL_NOAPPROVAL from '@salesforce/label/c.QuotePricing_NoApproval';
import LABEL_OUTOFDATE from '@salesforce/label/c.QuotePricing_OutOfDate';
import LABEL_UNKNOWNERROR from '@salesforce/label/c.QuotePricing_UnknownError';

const WARNING_BADGE_CLASS = 'slds-badge slds-theme_warning';
const OK_BADGE_CLASS = 'slds-badge slds-theme_success';

export default class QuotePricingSummary extends LightningElement {
    @api recordId;

    summary;
    error;
    isLoading = true;
    wiredResult;

    labels = {
        title: LABEL_TITLE,
        refresh: LABEL_REFRESH,
        loading: LABEL_LOADING,
        errorTitle: LABEL_ERRORTITLE,
        empty: LABEL_EMPTY,
        colProduct: LABEL_COLPRODUCT,
        colQuantity: LABEL_COLQUANTITY,
        colListPrice: LABEL_COLLISTPRICE,
        colDiscount: LABEL_COLDISCOUNT,
        colNetPrice: LABEL_COLNETPRICE,
        totalList: LABEL_TOTALLIST,
        totalNet: LABEL_TOTALNET,
        avgDiscount: LABEL_AVGDISCOUNT,
        approvalLevel: LABEL_APPROVALLEVEL,
        status: LABEL_STATUS,
        noApproval: LABEL_NOAPPROVAL,
        outOfDate: LABEL_OUTOFDATE,
        unknownError: LABEL_UNKNOWNERROR
    };

    columns = [
        { label: LABEL_COLPRODUCT, fieldName: 'productName', type: 'text' },
        { label: LABEL_COLQUANTITY, fieldName: 'quantity', type: 'number', cellAttributes: { alignment: 'right' } },
        { label: LABEL_COLLISTPRICE, fieldName: 'listPrice', type: 'currency' },
        {
            label: LABEL_COLDISCOUNT,
            fieldName: 'discountFraction',
            type: 'percent',
            typeAttributes: { minimumFractionDigits: 2, maximumFractionDigits: 2 }
        },
        { label: LABEL_COLNETPRICE, fieldName: 'netPrice', type: 'currency' }
    ];

    @wire(getPricingSummary, { opportunityId: '$recordId' })
    wiredSummary(result) {
        this.wiredResult = result;
        const { data, error } = result;
        if (data) {
            this.summary = data;
            this.error = undefined;
            this.isLoading = false;
        } else if (error) {
            this.summary = undefined;
            this.error = reduceError(error);
            this.isLoading = false;
        }
    }

    get hasLines() {
        return !!this.summary && Array.isArray(this.summary.lines) && this.summary.lines.length > 0;
    }

    get rows() {
        if (!this.hasLines) {
            return [];
        }
        return this.summary.lines.map((line) => ({
            id: line.id,
            productName: line.productName,
            quantity: line.quantity,
            listPrice: line.listPrice,
            discountFraction: (line.discountPercent || 0) / 100,
            netPrice: line.netPrice
        }));
    }

    get displayStatus() {
        return this.summary ? this.summary.effectiveStatus || this.summary.discountStatus : '';
    }

    get isOutOfDate() {
        return !!this.summary && this.summary.isOutOfDate === true;
    }

    get approvalBadgeLabel() {
        if (!this.summary) {
            return '';
        }
        return this.summary.requiresApproval ? this.summary.approvalLevel : LABEL_NOAPPROVAL;
    }

    get approvalBadgeClass() {
        return this.summary && this.summary.requiresApproval ? WARNING_BADGE_CLASS : OK_BADGE_CLASS;
    }

    async handleRefresh() {
        this.isLoading = true;
        try {
            await refreshApex(this.wiredResult);
        } finally {
            this.isLoading = false;
        }
    }
}

function reduceError(error) {
    if (error && error.body && typeof error.body.message === 'string') {
        return error.body.message;
    }
    if (error && typeof error.message === 'string') {
        return error.message;
    }
    return LABEL_UNKNOWNERROR;
}
