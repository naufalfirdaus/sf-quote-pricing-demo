import { createElement } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import QuotePricingSummary from 'c/quotePricingSummary';
import getPricingSummary from '@salesforce/apex/QuotePricingController.getPricingSummary';
import LABEL_EMPTY from '@salesforce/label/c.QuotePricing_Empty';
import LABEL_ERROR_TITLE from '@salesforce/label/c.QuotePricing_ErrorTitle';
import LABEL_OUT_OF_DATE from '@salesforce/label/c.QuotePricing_OutOfDate';
import LABEL_NO_APPROVAL from '@salesforce/label/c.QuotePricing_NoApproval';

jest.mock(
    '@salesforce/apex/QuotePricingController.getPricingSummary',
    () => {
        const { createApexTestWireAdapter } = require('@salesforce/sfdx-lwc-jest');
        return { default: createApexTestWireAdapter(jest.fn()) };
    },
    { virtual: true }
);

jest.mock(
    '@salesforce/apex',
    () => ({ refreshApex: jest.fn(() => Promise.resolve()) }),
    { virtual: true }
);

const SUMMARY_WITH_APPROVAL = {
    lines: [
        {
            id: '00kxx0000000001AAA',
            productName: 'Demo Widget',
            quantity: 1,
            listPrice: 100,
            discountPercent: 0,
            netPrice: 100
        },
        {
            id: '00kxx0000000002AAA',
            productName: 'Demo Gadget',
            quantity: 3,
            listPrice: 100,
            discountPercent: 20,
            netPrice: 240
        }
    ],
    totalListPrice: 400,
    totalNetPrice: 340,
    discountPercent: 15,
    approvalLevel: 'Manager',
    requiresApproval: true,
    discountStatus: 'Pending Approval',
    effectiveStatus: 'Pending Approval',
    isOutOfDate: false
};

const SUMMARY_WITHOUT_LINES = {
    lines: [],
    totalListPrice: 0,
    totalNetPrice: 0,
    discountPercent: 0,
    approvalLevel: 'Auto Approved',
    requiresApproval: false,
    discountStatus: 'Not Required',
    effectiveStatus: 'Not Required',
    isOutOfDate: false
};

function createComponent() {
    const element = createElement('c-quote-pricing-summary', { is: QuotePricingSummary });
    element.recordId = '006xx0000000001AAA';
    document.body.appendChild(element);
    return element;
}

function flushPromises() {
    return Promise.resolve()
        .then(() => {})
        .then(() => {})
        .then(() => {});
}

describe('c-quote-pricing-summary', () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it('shows a spinner while the data is loading', () => {
        const element = createComponent();

        expect(element.shadowRoot.querySelector('lightning-spinner')).not.toBeNull();
        expect(element.shadowRoot.querySelector('lightning-datatable')).toBeNull();
        expect(element.shadowRoot.querySelector('.error')).toBeNull();
    });

    it('renders lines, totals and the approval badge', async () => {
        const element = createComponent();
        getPricingSummary.emit(SUMMARY_WITH_APPROVAL);
        await flushPromises();

        const table = element.shadowRoot.querySelector('lightning-datatable');
        expect(table).not.toBeNull();
        expect(table.data).toHaveLength(2);
        expect(table.data[1]).toEqual({
            id: '00kxx0000000002AAA',
            productName: 'Demo Gadget',
            quantity: 3,
            listPrice: 100,
            discountFraction: 0.2,
            netPrice: 240
        });
        expect(table.columns.map((column) => column.fieldName)).toEqual([
            'productName',
            'quantity',
            'listPrice',
            'discountFraction',
            'netPrice'
        ]);
        expect(element.shadowRoot.querySelector('.total-list lightning-formatted-number').value).toBe(400);
        expect(element.shadowRoot.querySelector('.total-net lightning-formatted-number').value).toBe(340);
        expect(element.shadowRoot.querySelector('.total-discount lightning-formatted-number').value).toBe(15);

        const badge = element.shadowRoot.querySelector('.slds-badge');
        expect(badge.textContent).toBe('Manager');
        expect(badge.classList.contains('slds-theme_warning')).toBe(true);
        expect(element.shadowRoot.querySelector('.discount-status').textContent.trim()).toBe('Pending Approval');
        expect(element.shadowRoot.querySelector('lightning-spinner')).toBeNull();
    });

    it('shows a success badge when no approval is required', async () => {
        const element = createComponent();
        getPricingSummary.emit({
            ...SUMMARY_WITH_APPROVAL,
            approvalLevel: 'Auto Approved',
            requiresApproval: false,
            discountStatus: 'Not Required'
        });
        await flushPromises();

        const badge = element.shadowRoot.querySelector('.slds-badge');
        expect(badge.textContent).toBe(LABEL_NO_APPROVAL);
        expect(badge.classList.contains('slds-theme_success')).toBe(true);
    });

    it('shows the effective status and an out-of-date message when tiers changed', async () => {
        const element = createComponent();
        getPricingSummary.emit({
            ...SUMMARY_WITH_APPROVAL,
            approvalLevel: 'Auto Approved',
            requiresApproval: false,
            discountStatus: 'Pending Approval',
            effectiveStatus: 'Not Required',
            isOutOfDate: true
        });
        await flushPromises();

        expect(element.shadowRoot.querySelector('.slds-badge').textContent).toBe(LABEL_NO_APPROVAL);
        expect(element.shadowRoot.querySelector('.discount-status').textContent.trim()).toBe('Not Required');
        expect(element.shadowRoot.querySelector('.out-of-date').textContent.trim()).toBe(LABEL_OUT_OF_DATE);
    });

    it('does not show the out-of-date message when the data is current', async () => {
        const element = createComponent();
        getPricingSummary.emit(SUMMARY_WITH_APPROVAL);
        await flushPromises();

        expect(element.shadowRoot.querySelector('.out-of-date')).toBeNull();
    });

    it('shows the empty message when the opportunity has no lines', async () => {
        const element = createComponent();
        getPricingSummary.emit(SUMMARY_WITHOUT_LINES);
        await flushPromises();

        expect(element.shadowRoot.querySelector('.empty').textContent).toBe(LABEL_EMPTY);
        expect(element.shadowRoot.querySelector('lightning-datatable')).toBeNull();
        expect(element.shadowRoot.querySelector('lightning-spinner')).toBeNull();
    });

    it('shows the server error message when loading fails', async () => {
        const element = createComponent();
        getPricingSummary.error({ message: 'Opportunity not found or you do not have access to it.' });
        await flushPromises();

        expect(element.shadowRoot.querySelector('.error')).not.toBeNull();
        expect(element.shadowRoot.querySelector('.error .slds-text-heading_small').textContent).toBe(
            LABEL_ERROR_TITLE
        );
        expect(element.shadowRoot.querySelector('.error-message').textContent).toBe(
            'Opportunity not found or you do not have access to it.'
        );
        expect(element.shadowRoot.querySelector('lightning-datatable')).toBeNull();
        expect(element.shadowRoot.querySelector('lightning-spinner')).toBeNull();
    });

    it('refreshes the wired data when the refresh button is clicked', async () => {
        const element = createComponent();
        getPricingSummary.emit(SUMMARY_WITH_APPROVAL);
        await flushPromises();

        element.shadowRoot.querySelector('.refresh-button').click();
        await flushPromises();

        expect(refreshApex).toHaveBeenCalledTimes(1);
    });
});
