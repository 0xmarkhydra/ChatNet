package main

import (
	"errors"
	"net/http"
	"net/netip"
	"strings"
)

func parseTrustedProxies(value string) ([]netip.Prefix, error) {
	if strings.TrimSpace(value) == "" {
		return nil, nil
	}
	var prefixes []netip.Prefix
	for _, entry := range strings.Split(value, ",") {
		prefix, err := netip.ParsePrefix(strings.TrimSpace(entry))
		if err != nil || prefix.Addr().Is4In6() || prefix.Bits() == 0 {
			return nil, errors.New("invalid AUTH_TRUSTED_PROXY_CIDRS")
		}
		prefixes = append(prefixes, prefix.Masked())
	}
	return prefixes, nil
}

func clientIP(r *http.Request, trusted []netip.Prefix) string {
	peer, err := netip.ParseAddrPort(strings.TrimSpace(r.RemoteAddr))
	var address netip.Addr
	if err == nil {
		address = peer.Addr().Unmap()
	} else {
		address, err = netip.ParseAddr(strings.TrimSpace(r.RemoteAddr))
		if err != nil {
			return "unknown"
		}
		address = address.Unmap()
	}
	isTrusted := func(addr netip.Addr) bool {
		for _, prefix := range trusted {
			if prefix.Contains(addr) {
				return true
			}
		}
		return false
	}
	// Temporary: without AUTH_TRUSTED_PROXY_CIDRS every user behind the gateway
	// would share one rate limit, so take the first forwarded address from an
	// internal peer. A client can forge it; set the CIDRs to close that gap.
	if len(trusted) == 0 && (address.IsLoopback() || address.IsPrivate()) {
		first, _, _ := strings.Cut(r.Header.Get("X-Forwarded-For"), ",")
		if client, err := netip.ParseAddr(strings.TrimSpace(first)); err == nil && client.Zone() == "" {
			return client.Unmap().String()
		}
		return address.String()
	}
	if !isTrusted(address) {
		return address.String()
	}
	forwarded := strings.Join(r.Header.Values("X-Forwarded-For"), ",")
	if forwarded == "" || len(forwarded) > 4096 {
		return address.String()
	}
	hops := strings.Split(forwarded, ",")
	if len(hops) > 32 {
		return address.String()
	}
	for i := len(hops) - 1; i >= 0 && isTrusted(address); i-- {
		hop, err := netip.ParseAddr(strings.TrimSpace(hops[i]))
		if err != nil || hop.Zone() != "" {
			return address.String()
		}
		address = hop.Unmap()
	}
	return address.String()
}
