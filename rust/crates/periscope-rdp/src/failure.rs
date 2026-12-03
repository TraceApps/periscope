//! Why an RDP connection failed, as a stable code the app and the web
//! console put in their own words (the shared `rdpErr...` strings), with
//! IronRDP's own text kept for Details.
//!
//! The code travels at the front of the error text, `[rdp:<code>] <text>`,
//! since a failure reaches the app (BridgeEvent::Error) and the web console
//! (the server's screen.rs) as text. [split] takes it back off.
//!
//! The table here is the one place IronRDP's words (its negotiation failure
//! codes, sspi's CredSSP status names) are read; the words people see are in
//! `lib/l10n/app_en.arb`.

/// Codes, as sent. Each has an `rdpErr...` string on both faces.
pub const NLA_REQUIRED: &str = "nla-required";
pub const TLS_REQUIRED: &str = "tls-required";
pub const OLD_SECURITY_ONLY: &str = "old-security-only";
pub const ENTRA_REQUIRED: &str = "entra-required";
pub const CLIENT_CERTIFICATE: &str = "client-certificate";
pub const NO_SERVER_CERTIFICATE: &str = "no-server-certificate";
pub const WRONG_PASSWORD: &str = "wrong-password";
pub const PASSWORD_EXPIRED: &str = "password-expired";
pub const ACCOUNT_LOCKED: &str = "account-locked";
pub const ACCOUNT_DISABLED: &str = "account-disabled";
pub const NOT_ALLOWED: &str = "not-allowed";
pub const LICENSING: &str = "licensing";
pub const TLS: &str = "tls";
pub const GATEWAY: &str = "gateway";
pub const GATEWAY_SIGN_IN: &str = "gateway-sign-in";
/// The gateway's resource policy doesn't let this account reach the computer.
pub const GATEWAY_DENIED: &str = "gateway-denied";
/// The gateway itself couldn't be reached (its name, a refusal, no answer).
pub const GATEWAY_UNREACHABLE: &str = "gateway-unreachable";

/// Which code a Remote Desktop Gateway's failure is: by its HTTP answer, or
/// by whether it was reached at all ([text], its words, when it wasn't).
pub fn of_gateway(status: Option<u16>, connect: bool, text: &str) -> &'static str {
    let lower = text.to_lowercase();
    match status {
        Some(401) => GATEWAY_SIGN_IN,
        Some(403) => GATEWAY_DENIED,
        Some(_) => GATEWAY,
        None if connect
            || ["refused", "timed out", "timeout", "resolve", "lookup", "dns", "unreachable", "no route", "reset"]
                .iter()
                .any(|w| lower.contains(w)) =>
        {
            GATEWAY_UNREACHABLE
        }
        None => GATEWAY,
    }
}
/// Why the computer ended a session (its ErrorInfo), each with words too.
pub const ENDED_OTHER_CONNECTION: &str = "ended-other-connection";
pub const ENDED_IDLE: &str = "ended-idle";
pub const ENDED_TIME_LIMIT: &str = "ended-time-limit";
pub const ENDED_SIGNED_OUT: &str = "ended-signed-out";
pub const ENDED_BY_ADMIN: &str = "ended-by-admin";
pub const ENDED_SHUTDOWN: &str = "ended-shutdown";

/// Which code the computer's reason for ending a session is (IronRDP's
/// words for its ErrorInfo, server_error_info.rs), if it's one to say.
pub fn classify_end(reason: &str) -> Option<&'static str> {
    const TABLE: &[(&[&str], &str)] = &[
        (&["Another user connected to the server"], ENDED_OTHER_CONNECTION),
        (&["idle session limit timer"], ENDED_IDLE),
        (&["active session limit timer"], ENDED_TIME_LIMIT),
        (&["initiated by the user logging off"], ENDED_SIGNED_OUT),
        (&["initiated by an administrative tool", "forced logoff initiated by an administrative tool"], ENDED_BY_ADMIN),
        (&["busy shutting down", "busy rebooting"], ENDED_SHUTDOWN),
        (&["insufficient access privileges"], NOT_ALLOWED),
        (&["[Protocol independent licensing error]"], LICENSING),
    ];
    TABLE.iter().find(|(signs, _)| signs.iter().any(|s| reason.contains(s))).map(|(_, code)| *code)
}

/// The end of a session the computer said [reason] for, as sent: [what]
/// (SERVER_ENDED, which the faces look for at the front), then the code
/// when there is one, then the reason.
pub fn ended(what: &str, reason: &str) -> String {
    match classify_end(reason) {
        Some(code) => format!("{what}: [rdp:{code}] {reason}"),
        None => format!("{what}: {reason}"),
    }
}

/// Which code a connector's failure is, from what it is (the negotiation's
/// failure code, the CredSSP status the computer answered with), its text
/// as a last resort.
pub fn of_connector(e: &ironrdp::connector::ConnectorError) -> Option<&'static str> {
    use ironrdp::connector::ConnectorErrorKind;
    use ironrdp::pdu::nego::FailureCode;
    match e.kind() {
        ConnectorErrorKind::Negotiation(failure) => match failure.code() {
            FailureCode::HYBRID_REQUIRED_BY_SERVER => Some(NLA_REQUIRED),
            FailureCode::SSL_REQUIRED_BY_SERVER => Some(TLS_REQUIRED),
            FailureCode::SSL_NOT_ALLOWED_BY_SERVER => Some(OLD_SECURITY_ONLY),
            FailureCode::SSL_CERT_NOT_ON_SERVER => Some(NO_SERVER_CERTIFICATE),
            FailureCode::SSL_WITH_USER_AUTH_REQUIRED_BY_SERVER => Some(CLIENT_CERTIFICATE),
            FailureCode::ENTRA_AUTH_REQUIRED_BY_SERVER => Some(ENTRA_REQUIRED),
            _ => None,
        },
        ConnectorErrorKind::Credssp(sspi) => sspi.nstatus.and_then(|status| classify(status.name()?)),
        ConnectorErrorKind::AccessDenied => Some(NOT_ALLOWED),
        // Its text, read without IronRDP's source locations (classify).
        _ => classify(&format!("{:#}", e.report())),
    }
}

/// [what] and the connector's failure, with its code in front when it has one.
pub fn connector(what: &str, e: &ironrdp::connector::ConnectorError) -> String {
    let text = format!("{what}: {:#}", e.report());
    match of_connector(e) {
        Some(code) => tag(code, &text),
        None => text,
    }
}

/// Which code IronRDP's (or sspi's) text for a failure is, if it's one
/// people can act on. Most specific first: "CredSSP enhanced RDP security
/// required" also contains "enhanced RDP security required".
pub fn classify(text: &str) -> Option<&'static str> {
    // IronRDP's report names where each error was raised ("[negotiation @
    // .../license_exchange.rs:131]"): a file's name is no reason.
    let text = &without_locations(text);
    const TABLE: &[(&[&str], &str)] = &[
        // The negotiation's failure codes (ironrdp-pdu nego.rs).
        // The connector's words for them (ironrdp-connector lib.rs), and
        // the PDU's (ironrdp-pdu nego.rs).
        (&["server requires Enhanced RDP Security with CredSSP", "CredSSP enhanced RDP security required by server"], NLA_REQUIRED),
        (&["with Microsoft Entra authentication", "Entra enhanced RDP security required by server"], ENTRA_REQUIRED),
        (&["with TLS and client certificate", "TLS certificate-based client authentication required by server"], CLIENT_CERTIFICATE),
        (&["server requires Enhanced RDP Security with TLS or CredSSP", "enhanced RDP security required by server"], TLS_REQUIRED),
        (&["server only supports Standard RDP Security", "enhanced RDP security not allowed by server"], OLD_SECURITY_ONLY),
        (&["server lacks valid authentication certificate", "no valid TLS authentication certificate on server"], NO_SERVER_CERTIFICATE),
        // CredSSP: the status the computer answered with (sspi's names).
        (&["STATUS_PASSWORD_EXPIRED", "STATUS_PASSWORD_MUST_CHANGE"], PASSWORD_EXPIRED),
        (&["STATUS_ACCOUNT_LOCKED_OUT"], ACCOUNT_LOCKED),
        (&["STATUS_ACCOUNT_DISABLED"], ACCOUNT_DISABLED),
        (
            &[
                "STATUS_LOGON_TYPE_NOT_GRANTED",
                "STATUS_LOGON_NOT_GRANTED",
                "STATUS_ACCOUNT_RESTRICTION",
                "STATUS_INVALID_LOGON_HOURS",
                "STATUS_INVALID_WORKSTATION",
                "STATUS_CTX_LOGON_DISABLED",
            ],
            NOT_ALLOWED,
        ),
        (&["STATUS_LOGON_FAILURE", "STATUS_WRONG_PASSWORD", "STATUS_NO_SUCH_USER", "STATUS_INVALID_ACCOUNT_NAME"], WRONG_PASSWORD),
        // The connector's own AccessDenied (the server's "denied" answer).
        (&["access denied"], NOT_ALLOWED),
    ];
    for (signs, code) in TABLE {
        if signs.iter().any(|s| text.contains(s)) {
            return Some(code);
        }
    }
    // The computer turning the license down (the connector's context for
    // its LicensingErrorMessage), not any error in the licensing code.
    if text.contains("LicensingErrorMessage") {
        return Some(LICENSING);
    }
    None
}

/// [text] without the " @ file:line" parts IronRDP's report puts in each
/// context's brackets.
fn without_locations(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(at) = rest.find(" @ ") {
        out.push_str(&rest[..at]);
        rest = match rest[at..].find(']') {
            Some(end) => &rest[at + end..],
            None => "",
        };
    }
    out.push_str(rest);
    out
}

/// [text] with [code] in front, for the faces to word.
pub fn tag(code: &str, text: &str) -> String {
    format!("[rdp:{code}] {text}")
}

/// [text], with its code in front when [classify] knows it.
#[cfg(test)]
fn tagged(text: String) -> String {
    match classify(&text) {
        Some(code) => tag(code, &text),
        None => text,
    }
}

/// The code in [text] (at its front, or after SERVER_ENDED's words), and
/// the text without it.
pub fn split(text: &str) -> (Option<&str>, String) {
    if let Some(at) = text.find("[rdp:")
        && let Some((code, tail)) = text[at + 5..].split_once("] ")
        && !code.is_empty()
        && code.bytes().all(|b| b.is_ascii_lowercase() || b == b'-')
    {
        return (Some(code), format!("{}{tail}", &text[..at]));
    }
    (None, text.to_owned())
}

/// Whether trying again by itself can't help: everything here but a broken
/// secure connection or a gateway that may have been busy. A sign-in turned
/// down is never retried (three in a row can lock an account).
pub fn is_final(code: &str) -> bool {
    !matches!(code, TLS | GATEWAY | GATEWAY_UNREACHABLE | ENDED_SHUTDOWN)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ironrdps_words_have_codes() {
        // As IronRDP reports them (`{:#}` of the connector's error).
        let cases = [
            ("negotiation failed: [negotiation] negotiation failure: CredSSP enhanced RDP security required by server", Some(NLA_REQUIRED)),
            ("negotiation failed: negotiation failure: enhanced RDP security required by server", Some(TLS_REQUIRED)),
            ("negotiation failed: negotiation failure: enhanced RDP security not allowed by server", Some(OLD_SECURITY_ONLY)),
            ("negotiation failed: negotiation failure: Entra enhanced RDP security required by server", Some(ENTRA_REQUIRED)),
            ("negotiation failed: negotiation failure: TLS certificate-based client authentication required by server", Some(CLIENT_CERTIFICATE)),
            ("negotiation failed: no valid TLS authentication certificate on server", Some(NO_SERVER_CERTIFICATE)),
            ("could not finalize connection: CredSSP: InvalidToken: CredSSP server returned an error status; status is STATUS_LOGON_FAILURE [0xc000006d]", Some(WRONG_PASSWORD)),
            ("could not finalize connection: CredSSP: InvalidToken: CredSSP server returned an error status; status is STATUS_PASSWORD_EXPIRED [0xc0000071]", Some(PASSWORD_EXPIRED)),
            ("... status is STATUS_PASSWORD_MUST_CHANGE [0xc0000224]", Some(PASSWORD_EXPIRED)),
            ("... status is STATUS_ACCOUNT_LOCKED_OUT [0xc0000234]", Some(ACCOUNT_LOCKED)),
            ("... status is STATUS_ACCOUNT_DISABLED [0xc0000072]", Some(ACCOUNT_DISABLED)),
            ("... status is STATUS_LOGON_TYPE_NOT_GRANTED [0xc000015b]", Some(NOT_ALLOWED)),
            ("could not finalize connection: access denied", Some(NOT_ALLOWED)),
            ("could not finalize connection: [LicensingErrorMessage @ /home/x/.cargo/git/ironrdp-connector/src/license_exchange.rs:253] custom error, caused by: server license error: no license available", Some(LICENSING)),
            // An error raised in the licensing code that isn't the computer
            // turning the license down: its source file is no reason.
            ("could not finalize connection: [decode @ /home/x/.cargo/git/ironrdp-connector/src/license_exchange.rs:137] decode error", None),
            // The connector's own words, as a fake computer got them live.
            ("negotiation failed: [negotiation failure @ connection.rs:1424] negotiation failure: server requires Enhanced RDP Security with CredSSP, caused by: server requires Enhanced RDP Security with CredSSP", Some(NLA_REQUIRED)),
            ("negotiation failure: server requires Enhanced RDP Security with TLS or CredSSP", Some(TLS_REQUIRED)),
            ("negotiation failure: server only supports Standard RDP Security", Some(OLD_SECURITY_ONLY)),
            ("negotiation failure: server requires Enhanced RDP Security with Microsoft Entra authentication", Some(ENTRA_REQUIRED)),
            ("negotiation failure: server requires Enhanced RDP Security with TLS and client certificate", Some(CLIENT_CERTIFICATE)),
            ("negotiation failure: server lacks valid authentication certificate", Some(NO_SERVER_CERTIFICATE)),
            ("Connection refused (os error 111)", None),
        ];
        for (text, code) in cases {
            assert_eq!(classify(text), code, "{text}");
        }
    }

    #[test]
    fn a_gateways_failure_is_worded_by_what_it_answered() {
        assert_eq!(of_gateway(Some(401), false, ""), GATEWAY_SIGN_IN);
        assert_eq!(of_gateway(Some(403), false, ""), GATEWAY_DENIED);
        assert_eq!(of_gateway(Some(500), false, ""), GATEWAY);
        assert_eq!(of_gateway(None, true, "connection error"), GATEWAY_UNREACHABLE);
        assert_eq!(of_gateway(None, false, "custom, caused by: Connection refused (os error 111)"), GATEWAY_UNREACHABLE);
        assert_eq!(of_gateway(None, false, "failed to lookup address information"), GATEWAY_UNREACHABLE);
        assert_eq!(of_gateway(None, false, "gateway error 0x800759d8"), GATEWAY);
        assert!(!is_final(GATEWAY_UNREACHABLE) && is_final(GATEWAY_DENIED));
    }

    #[test]
    fn a_computers_reasons_for_ending_have_codes() {
        // IronRDP's words for the ErrorInfo the computer sends.
        let cases = [
            ("[Protocol independent error] The idle session limit timer on the server has elapsed", Some(ENDED_IDLE)),
            ("[Protocol independent error] The active session limit timer on the server has elapsed", Some(ENDED_TIME_LIMIT)),
            ("[Protocol independent error] The disconnection was initiated by the user logging off his or her session on the server", Some(ENDED_SIGNED_OUT)),
            ("[Protocol independent error] The disconnection was initiated by an administrative tool on the server in another session", Some(ENDED_BY_ADMIN)),
            ("[Protocol independent error] The disconnection was due to a forced logoff initiated by an administrative tool on the server in another session", Some(ENDED_BY_ADMIN)),
            ("[Protocol independent error] The remote server is busy shutting down", Some(ENDED_SHUTDOWN)),
            ("[Protocol independent error] The user cannot connect to the server due to insufficient access privileges", Some(NOT_ALLOWED)),
            ("[Protocol independent licensing error] There are no Client Access Licenses available for the target remote computer", Some(LICENSING)),
            ("server initiated disconnect", None),
        ];
        for (reason, code) in cases {
            assert_eq!(classify_end(reason), code, "{reason}");
        }
    }

    #[test]
    fn a_connectors_failure_is_coded_by_what_it_is() {
        use ironrdp::connector::{ConnectorError, ConnectorErrorKind, NegotiationFailure};
        use ironrdp::pdu::nego::FailureCode;
        let nego = |code| ConnectorError::new("negotiation failure", ConnectorErrorKind::Negotiation(NegotiationFailure::from(code)));
        assert_eq!(of_connector(&nego(FailureCode::HYBRID_REQUIRED_BY_SERVER)), Some(NLA_REQUIRED));
        assert_eq!(of_connector(&nego(FailureCode::SSL_REQUIRED_BY_SERVER)), Some(TLS_REQUIRED));
        assert_eq!(of_connector(&nego(FailureCode::SSL_NOT_ALLOWED_BY_SERVER)), Some(OLD_SECURITY_ONLY));
        assert_eq!(of_connector(&nego(FailureCode::ENTRA_AUTH_REQUIRED_BY_SERVER)), Some(ENTRA_REQUIRED));
        let status = |n| {
            ConnectorError::new(
                "CredSSP",
                ConnectorErrorKind::Credssp(sspi::Error::new_with_nstatus(sspi::ErrorKind::InvalidToken, "CredSSP server returned an error status", sspi::credssp::NStatusCode(n))),
            )
        };
        assert_eq!(of_connector(&status(0xc000_006d)), Some(WRONG_PASSWORD));
        assert_eq!(of_connector(&status(0xc000_0071)), Some(PASSWORD_EXPIRED));
        assert_eq!(of_connector(&status(0xc000_0234)), Some(ACCOUNT_LOCKED));
        assert_eq!(of_connector(&status(0xc000_015b)), Some(NOT_ALLOWED));
        assert!(connector("negotiation failed", &nego(FailureCode::HYBRID_REQUIRED_BY_SERVER)).starts_with("[rdp:nla-required] negotiation failed: "));
    }

    #[test]
    fn a_code_goes_there_and_back() {
        let sent = tagged("negotiation failed: CredSSP enhanced RDP security required by server".into());
        assert_eq!(split(&sent), (Some(NLA_REQUIRED), "negotiation failed: CredSSP enhanced RDP security required by server".to_owned()));
        // Untagged text stays as it was.
        assert_eq!(tagged("Connection refused".into()), "Connection refused");
        assert_eq!(split("Connection refused"), (None, "Connection refused".to_owned()));
        assert_eq!(split("[rdp:Bad Code] x"), (None, "[rdp:Bad Code] x".to_owned()));
        // An end's code comes after the words that say the computer ended it.
        let end = ended("server ended the session", "[Protocol independent error] Another user connected to the server, forcing the disconnection of the current connection");
        assert!(end.starts_with("server ended the session: [rdp:ended-other-connection] "), "{end}");
        assert_eq!(split(&end), (Some(ENDED_OTHER_CONNECTION), "server ended the session: [Protocol independent error] Another user connected to the server, forcing the disconnection of the current connection".to_owned()));
        assert_eq!(ended("server ended the session", "server initiated disconnect"), "server ended the session: server initiated disconnect");
        assert!(is_final(WRONG_PASSWORD) && is_final(NLA_REQUIRED) && !is_final(TLS));
    }
}
