# Security

PAT is signed with one self-signed certificate named `PAT Development`. The `.p12` and its password live as secrets on the protected GitHub environment `release`, and a release job cannot read them until a required reviewer approves the run.

If the `.p12` or the password leaks, generate a new certificate with `Scripts/make-signing-cert.sh`, replace both secrets on the `release` environment, and grant Accessibility and Screen Recording on the Mac once more. The new certificate is a different app as far as macOS is concerned, so the old grants do not carry over.

Pull requests build and test without a signature and without those secrets. The release workflow does not run on pull requests, and it does not use `pull_request_target`.
