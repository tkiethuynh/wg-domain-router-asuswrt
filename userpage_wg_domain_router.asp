<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
<html xmlns="http://www.w3.org/1999/xhtml">
<head>
<meta http-equiv="X-UA-Compatible" content="IE=Edge">
<meta http-equiv="Content-Type" content="text/html; charset=utf-8" />
<meta http-equiv="Cache-Control" content="no-cache, no-store, must-revalidate">
<meta http-equiv="Pragma" content="no-cache">
<meta http-equiv="Expires" content="-1">
<link rel="shortcut icon" href="images/favicon.png">
<link rel="icon" href="images/favicon.png">
<title>VPN - WG Domain Router (WireGuard Domain Split-Tunnel)</title>
<link rel="stylesheet" type="text/css" href="index_style.css">
<link rel="stylesheet" type="text/css" href="form_style.css">
<script type="text/javascript" src="/js/jquery.js"></script>
<script type="text/javascript" src="/js/httpApi.js"></script>
<script type="text/javascript" src="/state.js"></script>
<script type="text/javascript" src="/general.js"></script>
<script type="text/javascript" src="/popup.js"></script>
<script type="text/javascript" src="/help.js"></script>
<script type="text/javascript" src="/client_function.js"></script>
<script type="text/javascript" src="/validator.js"></script>
<script type="text/javascript" src="/user/wg-domain-router/config.js"></script>
<script>
var custom_settings = <% get_custom_settings(); %> || {};

var fallbackConfig = window.wg_domain_router_config || {
    enabled: "1",
    wg_iface: "wgc1",
    ipset_name: "wg_domain_router",
    fwmark: "0x1000",
    wgc_mss: "1280",
    extra_mss_iface: "",
    extra_mss: "0",
    ipset_timeout: "86400",
    dns_intercept: "1",
    bypass_diversion: "1"
};

var stateReady = {
    config: false,
    domains: false,
    cidrs: false
};
var initialHadDomains = false;
var initialHadCidrs = false;

function SetCurrentPage() {
    var page = window.location.pathname.substring(1);
    document.form.next_page.value = page;
    document.form.current_page.value = page;
    document.formScriptActions.next_page.value = page;
    document.formScriptActions.current_page.value = page;
}

function updateApplyState() {
    var allReady = stateReady.config && stateReady.domains && stateReady.cidrs;
    $("#btn_apply").prop("disabled", !allReady);
    if (allReady) {
        $("#ui_load_warn").hide();
    }
}

function countNonEmptyLines(text) {
    if (!text) return 0;
    return text.split(/\r?\n/).filter(function(l) {
        var t = l.trim();
        return t.length > 0 && t.indexOf("#") !== 0;
    }).length;
}

function updateLineCounts() {
    $("#dom_count_lbl").text("(" + countNonEmptyLines($("#ui_domains_txt").val()) + " domains)");
    $("#cidr_count_lbl").text("(" + countNonEmptyLines($("#ui_cidrs_txt").val()) + " entries)");
}

function applyConfigToForm(cfg) {
    $("#ui_enabled").val(cfg.enabled === "0" ? "0" : "1");
    $("#ui_wg_iface").val(cfg.wg_iface || "wgc1");
    $("#ui_bypass_diversion").val(cfg.bypass_diversion === "0" ? "0" : "1");
    $("#ui_dns_intercept").val(cfg.dns_intercept === "0" ? "0" : "1");
    $("#ui_wgc_mss").val(cfg.wgc_mss !== undefined ? cfg.wgc_mss : "1280");
    $("#ui_extra_mss_iface").val(cfg.extra_mss_iface || "");
    $("#ui_extra_mss").val(cfg.extra_mss !== undefined ? cfg.extra_mss : "0");
    $("#ui_ipset_timeout").val(cfg.ipset_timeout !== undefined ? cfg.ipset_timeout : "86400");
}

function loadStatus() {
    $.ajax({
        url: "/user/wg-domain-router/status.json",
        cache: false,
        dataType: "json",
        success: function(st) {
            var badgeHtml = "";
            if (st.enabled === "1" && st.stopped !== "1") {
                badgeHtml = '<span style="background:#2E7D32; color:#FFF; padding:2px 8px; border-radius:3px; font-weight:bold;">ENABLED</span>';
            } else if (st.enabled === "1" && st.stopped === "1") {
                badgeHtml = '<span style="background:#C77800; color:#FFF; padding:2px 8px; border-radius:3px; font-weight:bold;">STOPPED</span>';
            } else {
                badgeHtml = '<span style="background:#B71C1C; color:#FFF; padding:2px 8px; border-radius:3px; font-weight:bold;">DISABLED</span>';
            }
            $("#st_enabled").html(badgeHtml);

            var wgDesc = st.wg_desc ? " (" + st.wg_desc + ")" : "";
            var wgIp = st.wg_ip ? " " + st.wg_ip : "";
            var wgMtu = st.wg_mtu ? " MTU " + st.wg_mtu : "";
            if (st.wg_up === "1") {
                $("#st_tunnel").html('<span style="color:#81C784; font-weight:bold;">' + (st.wg_iface || "wgc1") + ' UP</span>' + wgIp + wgMtu + wgDesc);
                $("#tr_wg_warn").hide();
            } else {
                $("#st_tunnel").html('<span style="color:#FFB74D; font-weight:bold;">' + (st.wg_iface || "wgc1") + ' DOWN</span>' + wgDesc);
                $("#tr_wg_warn").show();
            }

            $("#st_rule").html(st.rule_active === "1"
                ? '<span style="color:#81C784;">ACTIVE</span>'
                : '<span style="color:#E57373;">INACTIVE</span>');
            $("#st_ipset").text((st.ipset_name || "wg_domain_router") + ": " + (st.ipset_entries || "0") + " entries (" + (st.domain_count || "0") + " domains, " + (st.cidr_count || "0") + " CIDRs)");
            $("#st_refresh").text(st.last_refresh || "never");
        },
        error: function() {
            $("#st_enabled").text("Unavailable");
        }
    });
}

function initial() {
    SetCurrentPage();
    show_menu();
    $("#btn_apply").prop("disabled", true);
    applyConfigToForm(fallbackConfig);
    loadStatus();

    $.ajax({
        url: "/user/wg-domain-router/config.json",
        cache: false,
        dataType: "json",
        success: function(cfg) {
            if (cfg && typeof cfg === "object") {
                applyConfigToForm(cfg);
            }
            stateReady.config = true;
            updateApplyState();
        },
        error: function() {
            if (window.wg_domain_router_config) {
                stateReady.config = true;
                updateApplyState();
            } else {
                $("#ui_load_warn").text("Failed to load config.json; Apply disabled.").show();
            }
        }
    });

    $.ajax({
        url: "/user/wg-domain-router/domains.json",
        cache: false,
        dataType: "text",
        success: function(data) {
            var txt = data ? data.trim() : "";
            $("#ui_domains_txt").val(txt);
            initialHadDomains = countNonEmptyLines(txt) > 0;
            stateReady.domains = true;
            updateLineCounts();
            updateApplyState();
        },
        error: function() {
            $("#ui_load_warn").text("Failed to load domains.json; Apply disabled to prevent overwriting domains.").show();
        }
    });

    $.ajax({
        url: "/user/wg-domain-router/cidrs.json",
        cache: false,
        dataType: "text",
        success: function(data) {
            var txt = data ? data.trim() : "";
            $("#ui_cidrs_txt").val(txt);
            initialHadCidrs = countNonEmptyLines(txt) > 0;
            stateReady.cidrs = true;
            updateLineCounts();
            updateApplyState();
        },
        error: function() {
            $("#ui_load_warn").text("Failed to load cidrs.json; Apply disabled to prevent overwriting CIDRs.").show();
        }
    });
}

function isValidIPv4Cidr(entry) {
    var m = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?:\/(\d{1,2}))?$/.exec(entry);
    if (!m) return false;
    for (var i = 1; i <= 4; i++) {
        var oct = parseInt(m[i], 10);
        if (isNaN(oct) || oct < 0 || oct > 255) return false;
    }
    if (m[5] !== undefined) {
        var mask = parseInt(m[5], 10);
        if (isNaN(mask) || mask < 0 || mask > 32) return false;
    }
    return true;
}

function normalizeDomainJS(raw) {
    var d = raw.trim();
    if (d.length === 0 || d.indexOf("#") === 0) return "";
    d = d.replace(/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//, "");
    d = d.split(/[/?#:]/)[0];
    d = d.trim().toLowerCase();
    d = d.replace(/^\.+/, "").replace(/\.+$/, "");
    // Preserve explicit www. prefix so www.example.com can route independently from apex example.com
    return d;
}

function isValidDomainJS(d) {
    if (!d || d.indexOf("..") !== -1 || d.indexOf(".") <= 0) return false;
    return /^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$/.test(d);
}

function chunkIntoSettings(settings, prefix, items) {
    var chunkIdx = 0;
    var buf = "";
    for (var i = 0; i < items.length; i++) {
        var next = buf.length === 0 ? items[i] : (buf + "," + items[i]);
        if (next.length > 2400 && buf.length > 0) {
            if (chunkIdx > 9) return -1;
            settings[prefix + "_" + chunkIdx] = buf;
            chunkIdx++;
            buf = items[i];
        } else {
            buf = next;
        }
    }
    if (buf.length > 0) {
        if (chunkIdx > 9) return -1;
        settings[prefix + "_" + chunkIdx] = buf;
    }
    return 0;
}

function applyRule() {
    if (!(stateReady.config && stateReady.domains && stateReady.cidrs)) {
        alert("Configuration data is still loading. Please wait a moment and try again.");
        return;
    }

    var wgcMss = parseInt($("#ui_wgc_mss").val(), 10);
    if (isNaN(wgcMss) || wgcMss < 0 || wgcMss > 1500) {
        alert("WireGuard TCPMSS must be between 0 and 1500.");
        return;
    }

    var extraIface = ($("#ui_extra_mss_iface").val() || "").trim();
    if (extraIface !== "" && !/^[a-zA-Z0-9_.:-]{1,15}$/.test(extraIface)) {
        alert("Extra Tunnel Interface name must be empty or a valid Linux interface name (1-15 chars).");
        return;
    }

    var extraMss = parseInt($("#ui_extra_mss").val(), 10);
    if (isNaN(extraMss) || extraMss < 0 || extraMss > 1500) {
        alert("Extra Tunnel TCPMSS must be between 0 and 1500.");
        return;
    }

    var ipsetTimeout = parseInt($("#ui_ipset_timeout").val(), 10);
    if (isNaN(ipsetTimeout) || ipsetTimeout < 0 || ipsetTimeout > 2147483) {
        alert("IPSet DNS TTL must be between 0 and 2147483 seconds.");
        return;
    }

    // Parse & validate domains (preserving www.)
    var rawDomLines = ($("#ui_domains_txt").val() || "").split(/\r?\n/);
    var domItems = [];
    var domSeen = {};
    for (var i = 0; i < rawDomLines.length; i++) {
        var norm = normalizeDomainJS(rawDomLines[i]);
        if (norm === "") continue;
        if (!isValidDomainJS(norm)) {
            alert("Invalid domain on line " + (i + 1) + ": " + rawDomLines[i]);
            return;
        }
        if (!domSeen[norm]) {
            domSeen[norm] = true;
            domItems.push(norm);
        }
    }

    var domClear = "0";
    if (domItems.length === 0 && initialHadDomains) {
        if (!confirm("The Routed Domains list is empty. Are you sure you want to clear all routed domains?")) {
            return;
        }
        domClear = "1";
    }

    // Parse & validate static IPs / CIDRs
    var rawCidrLines = ($("#ui_cidrs_txt").val() || "").split(/\r?\n/);
    var cidrItems = [];
    var cidrSeen = {};
    for (var j = 0; j < rawCidrLines.length; j++) {
        var c = rawCidrLines[j].replace(/#.*$/, "").trim();
        if (c === "") continue;
        if (!isValidIPv4Cidr(c)) {
            alert("Invalid IPv4 or IPv4/CIDR on line " + (j + 1) + ": " + rawCidrLines[j]);
            return;
        }
        if (!cidrSeen[c]) {
            cidrSeen[c] = true;
            cidrItems.push(c);
        }
    }

    var cidrClear = "0";
    if (cidrItems.length === 0 && initialHadCidrs) {
        if (!confirm("The Static IPs / CIDRs list is empty. Are you sure you want to clear all static entries?")) {
            return;
        }
        cidrClear = "1";
    }

    var post_settings = {
        wgdr_enabled: $("#ui_enabled").val(),
        wgdr_wg_iface: $("#ui_wg_iface").val(),
        wgdr_bypass_diversion: $("#ui_bypass_diversion").val(),
        wgdr_dns_intercept: $("#ui_dns_intercept").val(),
        wgdr_wgc_mss: String(wgcMss),
        wgdr_extra_mss_iface: extraIface,
        wgdr_extra_mss: String(extraMss),
        wgdr_ipset_timeout: String(ipsetTimeout),
        wgdr_dom_clear: domClear,
        wgdr_cidr_clear: cidrClear
    };

    if (chunkIntoSettings(post_settings, "wgdr_dom", domItems) !== 0) {
        alert("Routed Domains list exceeds WebUI chunk capacity (max 10 x 2400 chars). Edit /jffs/addons/wg-domain-router/domains.txt via SSH.");
        return;
    }
    if (chunkIntoSettings(post_settings, "wgdr_cidr", cidrItems) !== 0) {
        alert("Static CIDRs list exceeds WebUI chunk capacity (max 10 x 2400 chars). Edit /jffs/addons/wg-domain-router/cidrs.txt via SSH.");
        return;
    }

    document.getElementById("amng_custom").value = JSON.stringify(post_settings);
    document.form.action_script.value = "start_wgdomainrouter";
    document.form.action_wait.value = "6";
    showLoading(6);
    document.form.submit();
    setTimeout(loadStatus, 6500);
}

function refreshIpsetNow() {
    document.formScriptActions.action_script.value = "start_wgdomainrouterrefresh";
    document.formScriptActions.action_wait.value = "5";
    showLoading(5);
    document.formScriptActions.submit();
    setTimeout(loadStatus, 5500);
}
</script>
</head>

<body onload="initial();" class="bg">
<div id="TopBanner"></div>
<div id="Loading" class="popup_bg"></div>
<iframe name="hidden_frame" id="hidden_frame" src="" width="0" height="0" frameborder="0"></iframe>

<form method="post" name="form" action="start_apply.htm" target="hidden_frame">
<input type="hidden" name="current_page" value="%%USER_ASP%%">
<input type="hidden" name="next_page" value="%%USER_ASP%%">
<input type="hidden" name="group_id" value="">
<input type="hidden" name="modified" value="0">
<input type="hidden" name="action_mode" value="apply">
<input type="hidden" name="action_wait" value="6">
<input type="hidden" name="first_time" value="">
<input type="hidden" name="action_script" value="start_wgdomainrouter">
<input type="hidden" name="preferred_lang" id="preferred_lang" value="<% nvram_get("preferred_lang"); %>">
<input type="hidden" name="firmver" value="<% nvram_get("firmver"); %>">
<input type="hidden" name="amng_custom" id="amng_custom" value="">

<table class="content" align="center" cellpadding="0" cellspacing="0">
  <tr>
    <td width="17">&nbsp;</td>
    <td valign="top" width="202">
      <div id="mainMenu"></div>
      <div id="subMenu"></div>
    </td>
    <td valign="top">
      <div id="tabMenu" class="submenuBlock"></div>
      <table width="98%" border="0" align="left" cellpadding="0" cellspacing="0">
        <tr>
          <td align="left" valign="top">
            <table width="760px" border="0" cellpadding="5" cellspacing="0" bordercolor="#6b8fa3" class="FormTitle" id="FormTitle">
              <tr>
                <td bgcolor="#4D595D" colspan="3" valign="top">
                  <div>&nbsp;</div>
                  <div class="formfonttitle">VPN - WG Domain Router (WireGuard Domain Split-Tunnel)</div>
                  <div style="margin:10px 0 10px 5px;" class="splitLine"></div>

                  <div id="ui_load_warn" style="display:none; margin:8px 5px; padding:8px 12px; background:#5D2A2A; border:1px solid #C62828; color:#FFCDD2; font-size:12px;"></div>

                  <table width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable" style="margin-bottom:12px;">
                    <thead>
                      <tr>
                        <td colspan="2">Live Tunnel &amp; IPSet Status
                          <span style="float:right; font-weight:normal;">
                            <a href="javascript:void(0);" onclick="loadStatus();" style="color:#FFF; text-decoration:underline;">Refresh Status</a>
                          </span>
                        </td>
                      </tr>
                    </thead>
                    <tr>
                      <th width="30%">Bypass State</th>
                      <td id="st_enabled">Loading...</td>
                    </tr>
                    <tr>
                      <th>WireGuard Tunnel</th>
                      <td id="st_tunnel">Loading...</td>
                    </tr>
                    <tr id="tr_wg_warn" style="display:none;">
                      <th>Tunnel Warning</th>
                      <td style="color:#FFB74D;">Selected WireGuard interface is currently DOWN. Check <a href="Advanced_WireguardClient_Content.asp" style="color:#FFF; text-decoration:underline;">WireGuard Client</a> settings.</td>
                    </tr>
                    <tr>
                      <th>Policy Rule (fwmark 0x1000)</th>
                      <td id="st_rule">Loading...</td>
                    </tr>
                    <tr>
                      <th>Active IPSet Entries</th>
                      <td id="st_ipset">Loading...</td>
                    </tr>
                    <tr>
                      <th>Last IPSet Refresh</th>
                      <td id="st_refresh">Loading...</td>
                    </tr>
                  </table>

                  <table width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable">
                    <thead>
                      <tr>
                        <td colspan="2">WG Domain Router Configuration</td>
                      </tr>
                    </thead>

                    <tr>
                      <th width="30%">Enable WG Domain Router</th>
                      <td>
                        <select id="ui_enabled" class="input_option">
                          <option value="1">Enabled</option>
                          <option value="0">Disabled</option>
                        </select>
                      </td>
                    </tr>

                    <tr>
                      <th>WireGuard Client Interface</th>
                      <td>
                        <select id="ui_wg_iface" class="input_option">
                          <option value="wgc1">wgc1 (WireGuard Client 1)</option>
                          <option value="wgc2">wgc2 (WireGuard Client 2)</option>
                          <option value="wgc3">wgc3 (WireGuard Client 3)</option>
                          <option value="wgc4">wgc4 (WireGuard Client 4)</option>
                          <option value="wgc5">wgc5 (WireGuard Client 5)</option>
                        </select>
                      </td>
                    </tr>

                    <tr>
                      <th>Routed Domains <span id="dom_count_lbl" style="font-weight:normal; color:#B0C0C5;"></span><br/><small>(One domain per line; <code>www.</code> is preserved)</small></th>
                      <td>
                        <textarea id="ui_domains_txt" class="input_text_table" rows="12" onkeyup="updateLineCounts();" onchange="updateLineCounts();" style="width:98%; font-family:monospace; background-color:#2F3A3E; color:#FFF; border:1px solid #566D7E;"></textarea>
                      </td>
                    </tr>

                    <tr>
                      <th>Static IPs / CIDRs <span id="cidr_count_lbl" style="font-weight:normal; color:#B0C0C5;"></span><br/><small>(One IPv4 or IPv4/CIDR per line; permanent timeout 0)</small></th>
                      <td>
                        <textarea id="ui_cidrs_txt" class="input_text_table" rows="8" onkeyup="updateLineCounts();" onchange="updateLineCounts();" style="width:98%; font-family:monospace; background-color:#2F3A3E; color:#FFF; border:1px solid #566D7E;"></textarea>
                      </td>
                    </tr>

                    <tr>
                      <th>Bypass Diversion (<code>server=/.../#</code>)</th>
                      <td>
                        <select id="ui_bypass_diversion" class="input_option">
                          <option value="1">Yes (route DNS via router upstream/DoT)</option>
                          <option value="0">No</option>
                        </select>
                      </td>
                    </tr>

                    <tr>
                      <th>LAN Port-53 DNS Intercept (<code>br0</code>)</th>
                      <td>
                        <select id="ui_dns_intercept" class="input_option">
                          <option value="1">Enabled</option>
                          <option value="0">Disabled</option>
                        </select>
                      </td>
                    </tr>

                    <tr>
                      <th>WireGuard TCPMSS Clamp<br/><small>(0 disables; e.g. 1280 for MTU 1320)</small></th>
                      <td>
                        <input type="text" id="ui_wgc_mss" class="input_6_table" maxlength="4" value="1280">
                      </td>
                    </tr>

                    <tr>
                      <th>Extra Tunnel Interface (optional)<br/><small>(e.g. <code>tailscale0</code>; leave blank if unused)</small></th>
                      <td>
                        <input type="text" id="ui_extra_mss_iface" class="input_15_table" maxlength="15" placeholder="e.g. tailscale0" value="">
                      </td>
                    </tr>

                    <tr>
                      <th>Extra Tunnel TCPMSS Clamp<br/><small>(0 disables; e.g. 1240 for MTU 1280)</small></th>
                      <td>
                        <input type="text" id="ui_extra_mss" class="input_6_table" maxlength="4" value="0">
                      </td>
                    </tr>

                    <tr>
                      <th>IPSet Dynamic Entry TTL (seconds)<br/><small>(0 disables timeout; default 86400)</small></th>
                      <td>
                        <input type="text" id="ui_ipset_timeout" class="input_12_table" maxlength="7" value="86400">
                      </td>
                    </tr>
                  </table>

                  <div class="apply_gen">
                    <input id="btn_apply" class="button_gen" type="button" onclick="applyRule();" value="Apply">
                    &nbsp;
                    <input id="btn_refresh" class="button_gen" type="button" onclick="refreshIpsetNow();" value="Refresh IPSet Now">
                  </div>
                </td>
              </tr>
            </table>
          </td>
        </tr>
      </table>
    </td>
    <td width="10" align="center" valign="top"></td>
  </tr>
</table>
</form>

<form method="post" name="formScriptActions" action="start_apply.htm" target="hidden_frame">
<input type="hidden" name="productid" value="<% nvram_get("productid"); %>">
<input type="hidden" name="current_page" value="%%USER_ASP%%">
<input type="hidden" name="next_page" value="%%USER_ASP%%">
<input type="hidden" name="action_mode" value="apply">
<input type="hidden" name="action_script" value="start_wgdomainrouterrefresh">
<input type="hidden" name="action_wait" value="5">
</form>

<div id="footer"></div>
</body>
</html>
