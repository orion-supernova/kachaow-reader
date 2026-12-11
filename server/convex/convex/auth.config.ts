// Convex Auth issues its own JWTs; the backend verifies them against the
// JWKS this deployment serves at CONVEX_SITE_URL/.well-known/jwks.json
// (the tunnel forwards /.well-known/* to the HTTP-actions origin).
// CONVEX_SITE_URL is set by the self-hosted backend container.
export default {
  providers: [
    {
      domain: process.env.CONVEX_SITE_URL,
      applicationID: 'convex',
    },
  ],
};
