PUBLIC_CACHEABLE_CATALOG_PATHS = frozenset({
    '/api/v1/catalog/categories/',
    '/api/v1/catalog/brands/',
    '/api/v1/catalog/series/',
    '/api/v1/catalog/cms/sections/',
    '/api/v1/catalog/business-settings/',
})


class NoStoreApiCacheMiddleware:
    """
    Sets strict no-store headers on all /api/ and /admin/ responses by default,
    while allowing short public SWR caching only on an explicit allowlist of
    non-personalized, unauthenticated GET catalog/CMS endpoints.
    """

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        response = self.get_response(request)
        path = request.path

        is_public_catalog_get = (
            request.method in ('GET', 'HEAD')
            and path in PUBLIC_CACHEABLE_CATALOG_PATHS
            and response.status_code == 200
            and not request.META.get('HTTP_AUTHORIZATION')
            and 'sessionid' not in request.COOKIES
            and request.GET.get('all', '').lower() != 'true'
        )

        if is_public_catalog_get:
            response['Cache-Control'] = 'public, max-age=60, stale-while-revalidate=300'
            return response

        if path.startswith('/api/') or path.startswith('/admin/'):
            response['Cache-Control'] = 'no-store, no-cache, must-revalidate, private'
            response['Pragma'] = 'no-cache'
            response['Expires'] = '0'
        return response
