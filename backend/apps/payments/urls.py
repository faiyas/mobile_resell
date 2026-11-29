from django.urls import path
from .views import (
    get_payment_qr_view, record_payout_view, payments_list_view, 
    payment_receipt_view, receipt_html_view, download_invoice_pdf_view,
    invoice_token_api_view, whatsapp_receipt_api_view
)

urlpatterns = [
    path('', payments_list_view, name='payments-list'),
    path('record-payout/', record_payout_view, name='payments-record-payout'),
    path('qr/<str:sale_id>/', get_payment_qr_view, name='payments-qr'),
    path('receipt/<str:sale_code>/', payment_receipt_view, name='payments-receipt'),
    path('receipt-view/<str:sale_code>/', receipt_html_view, name='payments-receipt-view'),
    path('download-pdf/<str:sale_code>/', download_invoice_pdf_view, name='payments-download-pdf'),
    path('invoice-token/<str:sale_code>/', invoice_token_api_view, name='payments-invoice-token'),
    path('whatsapp-receipt/<str:sale_code>/', whatsapp_receipt_api_view, name='payments-whatsapp-receipt'),
]
