#!/bin/bash
####################################################################################################
# Interactive Management Console for hide.me VPN for Linux CLI
# Written by @Jynx
# 
# https://github.com/jynxified
# https://jynxified.wordpress.com
# jynxified@proton.me
# 
# History:
# 1.2.3 (2026-12-06) - Bugfix: Status indicator now detects fast VPN location switches and refreshes the
#                      WAN IP tooltip; Added log entry when fetching the current WAN IP; Added CLAUDE.md
# 1.2.2 (2026-12-05) - Bugfixes: fixed 'next' action wrapping around to the first location too early due
#                      to a string instead of a numeric comparison; fixed disconnect, persistence check
#                      and location matching failing for location names with special characters, as
#                      getCurrentVpn now returns the unescaped location name; fixed connection type being
#                      overridden and wildcards being expanded by quoting user input passed to connectVpn
#                      and helpForAction.
# 1.2.1 (2026-10-21) - Optimized termination of a running instance of the status indicator.
# 1.2.0 (2026-10-20) - Added system tray status indicator (as separate script); added installer;
#                      fetching VPN locations updated to match the new hide.me page design; added
#                      error handling in case the list of available locations cannot be retrieved.
# 1.1.0 (2026-09-30) - Added action "pconnect" and handling of persistent connections; added hide.me
#                      access token check; improved output.
# 1.0.7 (2026-08-09) - Optimized IP information lookup and display.
# 1.0.6 (2026-07-30) - Location names no longer need to be case-sensitive, and entering partial names
#                      is now supported.
# 1.0.5 (2026-07-24) - Added action "locations"; added removal of "zombie" units; improved handling
#                      of locations with names that contain special characters; improved error handling;
#                      user experience and script feedback slightly improved.
# 1.0.1 (2026-07-09) - Added actions "shuffle", "next", and "dexit"; added help texts.
# 1.0.0 (2026-07-07) - Initial version.
#
# Disclaimer:
# This script is provided "as is" without any warranty of any kind, either expressed or implied.
# Use it entirely at your own risk. The author (that's me) shall not be liable for any damages,
# data loss, system failures, or serious trouble you, your relatives, their neighbors or beloved
# pets might get into caused by the use or misuse of this script.
#
# Licensed under "CC BY-NC-ND 4.0" (https://creativecommons.org/licenses/by-nc-nd/4.0/).
####################################################################################################

# Text colors & styles
BOLD="\e[1m"
BOLD_BLUE="\e[1;34m"
BLUE="\e[34m"
RED="\e[31m"
GREEN="\e[32m"
WHITE="\e[37m"
BOLD_MAGENTA="\e[1;35m"
MAGENTA="\e[35m"
YELLOW="\e[33m"
BLINK="\e[5m"
NC="\e[0m"

# Icons
ICON_MAIL="\U0001F4E7"
ICON_GITHUB="\u2699\uFE0F"
ICON_BLOG="\U0001F310"
ICON_LOCK_CLOSED="\U1F512"

# Name of the local hide.me service
HIDEME_SERVICE_NAME="hide.me"

# URL of the website where the hide.me VPN locations are listed
HIDEME_LOC_LIST_URL="https://hide.me/en/network"
# Array of fetched hide.me VPN locations
HIDEME_LOC_LIST=()

# URL of the service for IP information lookup
IP_INFO_URL="https://ipinfo.io/what-is-my-ip"

# Path of hide.me access token file
ACCESS_TOKEN_FILE="/opt/hide.me/accessToken.txt"

####################################################################################################
# Functions
####################################################################################################

#
# Check whether the hide.me access token is present. If it doesn’t exist, the program terminates.
# No token, no fun.   
#
function checkAccessToken {
    
    if [[ (! -e "$ACCESS_TOKEN_FILE") || (-d "$ACCESS_TOKEN_FILE") ]]
    then
        echo -e "${RED}hide.me access token file is either missing or not a file: $ACCESS_TOKEN_FILE${NC}"
        echo
        echo -e "${RED}This file is mandatory, you cannot use the hide.me/console without it. Therefore, please make${NC}"
        echo -e "${RED}sure that the path is valid, and if so, recreate the token file. Refer to the README file on${NC}"
        echo -e "${RED}how to do that.${NC}"
        exit 1
    fi
}

#
# Get current WAN IP with city, region, and nation.
#
function getWanIpInformation {

    IP_INFO=$(curl --max-time 10 -L --max-redirs 5 -s $IP_INFO_URL)
    ERROR_CODE=$?
    
    if [[ $ERROR_CODE -gt 0 ]]
    then
        echo -ne "${RED}Failed to look up IP information, error code $ERROR_CODE${NC}"
    fi
    
    if [[ "$IP_INFO" == "" || $(echo "$IP_INFO" | grep -F -c "\"error\"") != 0 || $(echo "$IP_INFO" | grep -F -c "Moved Permanently") != 0 ]]
    then
        echo -ne "${RED}Failed to look up IP information${NC}"
    fi
    
    WAN_IP=$(echo "$IP_INFO" | grep -F "\"ip\"" | sed -e 's/^.*: "//g' -e 's/".*$//g')
    IP_CITY=$(echo "$IP_INFO" | grep -F "\"city\"" | sed -e 's/^.*: "//g' -e 's/".*$//g')
    IP_REGION=$(echo "$IP_INFO" | grep -F "\"region\"" | sed -e 's/^.*: "//g' -e 's/".*$//g')
	IP_NATION=$(echo "$IP_INFO" | grep -F "\"country\"" | sed -e 's/^.*: "//g' -e 's/".*$//g')

	echo -ne "$WAN_IP${BLUE}/$IP_CITY${YELLOW}/$IP_REGION${MAGENTA}/$IP_NATION${NC}"
}

#
# Get the name of the currently connected VPN location (if any), as plain, unescaped text.
#
# Globals:
#   HIDEME_SERVICE_NAME
# Outputs:
#   The location name, or nothing if no hide.me unit is running. If several hide.me units are
#   running, only the first one is reported.
#
function getCurrentVpn {

    local unitName

    unitName=$(systemctl list-units --type=service --state=running --plain --no-legend \
        "${HIDEME_SERVICE_NAME}@*.service" | awk 'NR == 1 { print $1 }')

    if [[ -n "$unitName" ]]
    then
        echo -n "$(systemd-escape --unescape --instance -- "$unitName")"
    fi
}

#
# Get current VPN status
#
function getVpnStatus {

	CURRENT_VPN=$(getCurrentVpn)
	if [ "$CURRENT_VPN" != "" ]
	then
	
	    CONNECT_TYPE="${YELLOW}transient${NC}"
	    if [ "$(isCurrentVpnPersistent)" != "0" ]
	    then
	        CONNECT_TYPE="${GREEN}persistent${NC}"
	    fi
	
		echo -en "${ICON_LOCK_CLOSED}${GREEN}Connected${NC} to '${BLUE}$CURRENT_VPN${NC}' |$CONNECT_TYPE| -> $(getWanIpInformation)"
	else
		echo -en "${RED}Not connected${NC} -> $(getWanIpInformation)"
	fi
}

#
# Checks whether the current VPN connection is persistent or not.
#
# Return values:
#  - 0 : Current connection is transient.
#  - 1 : Current connection is persistent.
#
function isCurrentVpnPersistent {
    
    CURRENT_VPN=$(getCurrentVpn)
    if [ "$CURRENT_VPN" != "" ]
    then
        SERVICE_NAME=$(systemd-escape "$CURRENT_VPN")
        echo -n "$(systemctl is-enabled hide.me@"$SERVICE_NAME" | grep -F -c 'enabled')"
    else
        echo -n "0"
    fi
}

#
# Get a list of all available hide.me VPN locations in alphabetical order. This list is fetched
# from the official hide.me website to ensure it's as up to date as possible.
#
function getVpnList {

    printf '\r %b\r' "${YELLOW}${BLINK}Fetching VPN locations...${NC}"

    LOC_CNTR=1

    mapfile -t HIDEME_LOC_LIST < <(curl -s "$HIDEME_LOC_LIST_URL" | grep -F "aria-label=" | grep -F "ServerMap" \
        | sed -e 's/^.*aria-label="//g' -e 's/".*$//g' -e 's/,.*$//g' -e 's/ //g' \
            -e 'y/àáâãäåăèéêëìíîïòóôõöùúûüşçñ/aaaaaaaeeeeiiiiooooouuuuscn/' | sort)

    if [[ ${#HIDEME_LOC_LIST[@]} -gt 0 ]]
    then
        for HIDEME_LOC in "${HIDEME_LOC_LIST[@]}"
	    do
	        echo -e "$(printf "[%2d]" $LOC_CNTR) ${BLUE}\"$HIDEME_LOC\"${NC}*"
	        ((LOC_CNTR++))
	    done |xargs -L4 |column -t -o '     ' -s $'*' | sed 's/^/   /g'
	else
	    echo -e "  ${RED}Failed to fetch VPN locations, maybe the hide.me web page design has changed${NC}"
	    echo -e "  ${RED}or the page has moved to a different URL. Please contact me via mail or create${NC}"
	    echo -e "  ${RED}an issue so I can fix this:${NC}"
	    echo
	    echo -e "  ${BLUE}https://github.com/jynxified/hide-me-console/issues${NC}"
	fi
}

#
# Connect to a VPN location.
#
# Input parameters:
#  - [1] : Name or ID of the hide.me location to connect to
#  - [2] : Connection type. 1=transient, 2=persistent.
#
function connectVpn {

	NEW_VPN=$1
	CONNECT_TYPE=$2
	
	if [[ "$NEW_VPN" =~ ^[0-9]+$ ]] # ID of location
	then
	    if [[ "$NEW_VPN" -ge 1 && "$NEW_VPN" -le ${#HIDEME_LOC_LIST[@]} ]]
	    then
	    	NEW_VPN="${HIDEME_LOC_LIST[NEW_VPN - 1]}"
	    else
	    	echo -e " ${RED}Invalid location ID '$NEW_VPN', allowed range is [1,${#HIDEME_LOC_LIST[@]}].${NC}"
	    	NEW_VPN=""
	    fi
	fi

	if [ "$NEW_VPN" != "" ] # Name of location
	then
	    mapfile -d '' MATCHING_LOC_LIST < <(printf '%s\0' "${HIDEME_LOC_LIST[@]}" | grep -zi "$NEW_VPN")
	    
	    if [[ ${#MATCHING_LOC_LIST[@]} -gt 1 ]]
	    then
	        echo -e " ${YELLOW}The specified location name '${NEW_VPN}' is ambiguous, it matches ${#MATCHING_LOC_LIST[@]} locations. Please refine your input.${NC}"
	    elif [[ ${#MATCHING_LOC_LIST[@]} -eq 1 ]]
	    then

	        NEW_VPN="${MATCHING_LOC_LIST[0]}"
	        CURRENT_VPN="$(getCurrentVpn)"

	        if [ "$NEW_VPN" != "$CURRENT_VPN" ]
	        then
	    
	        	disconnectVpn

	        	SERVICE_NAME=$(systemd-escape "$NEW_VPN")
	        	
	            systemctl start "hide.me@$SERVICE_NAME"
	            ERROR_CODE=$?
	            if [ $ERROR_CODE != 0 ]
	            then
	                echo -e " ${RED}Failed to connect to '${BLUE}$NEW_VPN${RED}'${NC} (error code $ERROR_CODE)."
                    systemctl stop "hide.me@$SERVICE_NAME" # To clean up zombie units
	            else
	                if [ "$CONNECT_TYPE" == "2" ] # Create persistent connection
	                then
	                    systemctl enable "hide.me@$SERVICE_NAME" 2>/dev/null
	                fi
	            fi
	            
	        else
	            echo -e " ${RED}You are already connected to '${BLUE}$NEW_VPN${RED}'.${NC}"
	        fi
	    else
	        echo -e " ${RED}Unknown location '${BLUE}$NEW_VPN${RED}'.${NC}"
	    fi
	fi
}

#
# Select a random VPN location and ensure it's not the same as as the currently used one (if any).
# The function does a limited number of retries (5) to select a unique, unused location, otherwise
# it returns an empty string.
#
function shuffleVpnLocation {

    CURRENT_LOC=$(getCurrentVpn)
    SELECTED_SHUFFLE_LOC=""
    SHUFFLE_RETRY_CNTR=0
    while (( SHUFFLE_RETRY_CNTR < 5 ))
    do
        SHUFFLE_LOC_ID=$(( RANDOM % ${#HIDEME_LOC_LIST[@]} + 1 ))
        SHUFFLE_LOC="${HIDEME_LOC_LIST[SHUFFLE_LOC_ID - 1]}"
        if [ "$SHUFFLE_LOC" != "$CURRENT_LOC" ]
        then
            SELECTED_SHUFFLE_LOC=$SHUFFLE_LOC
            break
        else
            ((SHUFFLE_RETRY_CNTR++))
        fi
    done

    echo -n "$SELECTED_SHUFFLE_LOC"
}

#
# Select the ID of the VPN location that is following the current one in the sorted list of locations.
# If no connection is established yet, the first location is picked. Also, if the last location of the
# list was reached, the ID switches back to the first one.
#
function nextVpnLocationId {

    NEW_LOC_ID=1

    CURRENT_LOC=$(getCurrentVpn)
    if [ "$CURRENT_LOC" != "" ]
    then
        for CURRENT_LOC_ID in "${!HIDEME_LOC_LIST[@]}"
        do
            if [[ "${HIDEME_LOC_LIST[$CURRENT_LOC_ID]}" == "$CURRENT_LOC" ]]
            then
                NEW_LOC_ID=$CURRENT_LOC_ID
                ((NEW_LOC_ID++))
                break
            fi
            
        done

        if [[ $NEW_LOC_ID -lt ${#HIDEME_LOC_LIST[@]} ]]
        then
            ((NEW_LOC_ID++))
        else
            NEW_LOC_ID=1
        fi
    fi
    
    echo -n "$NEW_LOC_ID"
}

#
# Disconnect the current VPN (if any)
#
function disconnectVpn {

	CURRENT_VPN="$(getCurrentVpn)"
	IS_CURRENT_VPN_PERSISTENT="$(isCurrentVpnPersistent)"
	
	if [ "$CURRENT_VPN" != "" ]
	then
	    SERVICE_NAME=$(systemd-escape "$CURRENT_VPN")
		systemctl stop "hide.me@$SERVICE_NAME"
		ERROR_CODE=$?
		if [ $ERROR_CODE != 0 ]; then
		    echo -e " ${RED}Failed to disconnect from '${BLUE}$CURRENT_VPN${RED}'${NC} (error code $ERROR_CODE)."
		fi
		
		if [ "$IS_CURRENT_VPN_PERSISTENT" != "0" ]
		then
		    systemctl disable "hide.me@$SERVICE_NAME" 2>/dev/null
		fi
	fi
}

#
# Check whether the list of available VPN locations is populated or empty.
#
# Return values:
#  - 0 : List of VPN locations is populated.
#  - 1 : List of VPN locations is empty.
#
function verifyConnectionIsPossible {

    if [[ ${#HIDEME_LOC_LIST[@]} -eq 0 ]]
    then
        echo -e " ${RED}Cannot connect to a VPN location. The script was unable to retrieve the list of"
        echo -e " ${RED}available locations. Please either restart the script or use the 'l|locations'"
        echo -e " ${RED}action to refresh the list."
        return 1
    fi
    return 0
}

#
# Prints a detailed help text for a specific action
#
# Input parameters:
#  - [1] : The action a help is requested for
#
function helpForAction {

    ACTION_NAME=$1

    if [ "$ACTION_NAME" == "c" ] || [ "$ACTION_NAME" == "connect" ]
    then
        echo -e " ${BOLD_MAGENTA}Syntax: c[onnect] [ <location> | <id> ]${NC}"
        echo -e "    This action establishes a transient connection to a VPN location. It can be used with"
        echo -e "    or without a parameter. If used without a parameter, a random location from the list"
        echo -e "    gets picked. The parameter is either the name of the desired location or its ID from"
        echo -e "    the list. Names don't have to be case-sensitive, entering partial names is supported"
        echo -e "    as long as they map to a single location."
        echo -e "    Please note: this connection won't survive a reboot! If you need it to stick around"
        echo -e "    persistently, use ${BOLD}p|pconnect${NC} instead."
        
    elif [ "$ACTION_NAME" == "p" ] || [ "$ACTION_NAME" == "pconnect" ]
    then
        echo -e " ${BOLD_MAGENTA}Syntax: p[connect] [ <location> | <id> ]${NC}"
        echo -e "    This action establishes a persistent connection to a VPN location, i.e. it survives"
        echo -e "    system reboots and auto-reconnects until it is explicitly disconnected. That's the main"
        echo -e "    difference to ${BOLD}c|connect${NC}. It can be used with or without a parameter. If used without a"
        echo -e "    parameter, a random location from the list gets picked. The parameter is either the name"
        echo -e "    of the desired location or its ID from the list. Names don't have to be case-sensitive,"
        echo -e "    entering partial names is supported as long as they map to a single location."

    elif [ "$ACTION_NAME" == "d" ] || [ "$ACTION_NAME" == "disconnect" ]
    then
        echo -e " ${BOLD_MAGENTA}Syntax: d[isconnect]${NC}"
        echo -e "    This action disconnects from the current VPN location. If no connection is established"
        echo -e "    yet, the action does nothing at all."
        
    elif [ "$ACTION_NAME" == "s" ] || [ "$ACTION_NAME" == "shuffle" ]
    then
        echo -e " ${BOLD_MAGENTA}Syntax: s[huffle]${NC}"
        echo -e "    This action picks a random VPN location and establishes a connection to it. If there's"
        echo -e "    already an established connection to a location, it gets switched to the newly picked"
        echo -e "    location. The action ensures that not the same location gets picked and connected to"
        echo -e "    again. If the previous connection was persistent, the newly selected one will be as well."
        
    elif [ "$ACTION_NAME" == "n" ] || [ "$ACTION_NAME" == "next" ]
    then
        echo -e " ${BOLD_MAGENTA}Syntax: n[ext]${NC}"
        echo -e "    This action picks the location that follows the current one from the list and establishes"
        echo -e "    a connection to it. If no connection is established yet, the first location from the list"
        echo -e "    gets picked and connected to. If the last location from the list was reached, the first one"
        echo -e "    gets picked (round robin). If the previous connection was persistent, the newly selected"
        echo -e "    one will be as well."
        
    elif [ "$ACTION_NAME" == "i" ] || [ "$ACTION_NAME" == "info" ]
    then
        echo -e " ${BOLD_MAGENTA}Syntax: i[nfo]${NC}"
        echo -e "    This action prints the VPN connection status, i.e. if a connection is currently established,"
        echo -e "    and how the WAN IP currently looks like."
        
    elif [ "$ACTION_NAME" == "l" ] || [ "$ACTION_NAME" == "locations" ]
    then
        echo -e " ${BOLD_MAGENTA}Syntax: l[ocations]${NC}"
        echo -e "    This action refreshes the list of available VPN locations and displays it."
        
    elif [ "$ACTION_NAME" == "h" ] || [ "$ACTION_NAME" == "help" ]
    then
        echo -e " ${BOLD_MAGENTA}Syntax: h[elp] <action>${NC}"
        echo -e "    This action prints a help text on, well, an action (obviously). Try one of the other actions"
        echo -e "    together with help. Makes more sense."
        
    elif [ "$ACTION_NAME" == "e" ] || [ "$ACTION_NAME" == "exit" ]
    then
        echo -e " ${BOLD_MAGENTA}Syntax: e[xit]${NC}"
        echo -e "    This action exits the hide.me VPN console. If any VPN connection is current established, it"
        echo -e "    remains in that state and does not get disconnected. To manage it, just start the console again."
        
    elif [ "$ACTION_NAME" == "x" ] || [ "$ACTION_NAME" == "dexit" ]
    then
        echo -e " ${BOLD_MAGENTA}Syntax: d[exit]${NC}"
        echo -e "    This action disconnects any currently established VPN connections and exits the hide.me VPN"
        echo -e "    console afterwards."
        
    elif [ "$ACTION_NAME" == "" ]
    then
        echo -e " ${RED}No action specified, please use 'help' with the name of an action you want to get help for.${NC}"
    else
        echo -e " ${RED}Unknown action '$ACTION_NAME', no help text available.${NC}"
    fi
}

####################################################################################################
# Main code
####################################################################################################

echo 
echo -e "----------------------------------------------------------------------------------"
echo -e "                             ${BOLD_BLUE}>>${NC}   ${MAGENTA}hide${WHITE}.me${BOLD_BLUE}/${YELLOW}console${BOLD_BLUE}   <<${NC}"
echo -e "----------------------------------------------------------------------------------"
echo -e "                                   ${BOLD}Version 1.2.3${NC}"
echo -e "----------------------------------------------------------------------------------"
echo -e "    ${ICON_MAIL}jynxified@proton.me | ${ICON_GITHUB} ${BLUE}github.com/jynxified${NC} | ${ICON_BLOG}${BLUE}jynxified.wordpress.com${NC}"
echo -e "----------------------------------------------------------------------------------"
echo

if [[ "$1" != "" ]]
then
    echo -e "${YELLOW}Buddy, you don't need any arguments for this program. Also, it doesn't have any you${NC}"
    echo -e "${YELLOW}could use. It's an interactive console. Just run it as is and see what happens \U1F609.${NC}"
    echo
    echo -e "${YELLOW}Take a look at the README if you need more information. That's what it's for.${NC}"
    exit
fi

checkAccessToken

echo " Current VPN status : $(getVpnStatus)"
echo

echo " Available locations:"
echo

getVpnList

echo
echo " Available actions:"
echo

echo -e "   ${YELLOW} c | connect [<location>]${NC}\tConnect transiently to VPN location"
echo -e "   ${YELLOW} p | pconnect [<location>]${NC}\tConnect persistently to VPN location"
echo -e "   ${YELLOW} d | disconnect${NC}\t\tDisconnect current VPN location"
echo -e "   ${YELLOW} s | shuffle${NC}\t\t\tConnect to a random VPN location"
echo -e "   ${YELLOW} n | next${NC}\t\t\tConnect to VPN location following the current one"
echo -e "   ${YELLOW} i | info ${NC}\t\t\tPrint info on connection status"
echo -e "   ${YELLOW} l | locations${NC}\t\tRefresh and show available VPN locations"
echo -e "   ${YELLOW} h | help <action>${NC}\t\tPrint help for console action"
echo -e "   ${YELLOW} e | exit${NC}\t\t\tExit VPN console"
echo -e "   ${YELLOW} x | dexit${NC}\t\t\tDisconnect current VPN location and exit console"
echo
while :
do
	read -r -p " #> " HIDEME_ACTION
	
	if [[ "$HIDEME_ACTION" =~ ^connect' ' ]] || [[ "$HIDEME_ACTION" =~ ^c' ' ]] || [ "$HIDEME_ACTION" == "connect" ] || [ "$HIDEME_ACTION" == "c" ]  # Action: connect
	then
	
	    if verifyConnectionIsPossible
	    then
		    NEW_VPN=$(echo "$HIDEME_ACTION" | sed -E 's/^c(onnect)?[ ]?//g')
		    if [ "$NEW_VPN" == "" ]
		    then
		        NEW_VPN=$(shuffleVpnLocation)
		    fi
		    
		    printf '\r %b\r' "${YELLOW}${BLINK}Connecting transiently...${NC}"
		    connectVpn "$NEW_VPN" "1"
		fi
		
		echo -e " $(getVpnStatus)"

	elif [[ "$HIDEME_ACTION" =~ ^pconnect' ' ]] || [[ "$HIDEME_ACTION" =~ ^p' ' ]] || [ "$HIDEME_ACTION" == "pconnect" ] || [ "$HIDEME_ACTION" == "p" ]  # Action: pconnect
	then
		
	    if verifyConnectionIsPossible
	    then
		    NEW_VPN=$(echo "$HIDEME_ACTION" | sed -E 's/^p(connect)?[ ]?//g')
		    if [ "$NEW_VPN" == "" ]
		    then
		        NEW_VPN=$(shuffleVpnLocation)
		    fi
		    
		    printf '\r %b\r' "${YELLOW}${BLINK}Connecting persistently...${NC}"
		    connectVpn "$NEW_VPN" "2"
		fi
		
		echo -e " $(getVpnStatus)"
		
	elif [ "$HIDEME_ACTION" == "disconnect" ] || [ "$HIDEME_ACTION" == "d" ] # Action: disconnect
	then
	
		CURRENT_VPN="$(getCurrentVpn)"
		if [ "$CURRENT_VPN" != "" ]
		then
			printf '\r %b%s%b\r' "${YELLOW}${BLINK}Disconnecting from '${BLUE}" "$CURRENT_VPN" "${YELLOW}'...${NC}"
			disconnectVpn
			echo -e " $(getVpnStatus)"

		else
			echo -e " ${RED}Not connected to any VPN.${NC}"
		fi
	
	elif [ "$HIDEME_ACTION" == "shuffle" ] || [ "$HIDEME_ACTION" == "s" ] # Action: shuffle
	then
	
	    if verifyConnectionIsPossible
	    then
	        NEW_VPN=$(shuffleVpnLocation)
	        if [ "$NEW_VPN" != "" ]
	        then
	            CONNECT_MODE="1"
        	    CONNECT_MODE_TEXT="transiently"
	            if [ "$(isCurrentVpnPersistent)" != "0" ]
	            then
	                CONNECT_MODE="2"
                    CONNECT_MODE_TEXT="persistently"
	            fi
	            
	            printf '\r %b\r' "${YELLOW}${BLINK}Connecting $CONNECT_MODE_TEXT...${NC}"
		        connectVpn "$NEW_VPN" "$CONNECT_MODE"
	        else
	            echo -e " ${RED}Failed to shuffle a unique VPN location, try again or use a manual disconnect|connect.${NC}"
	        fi
	    fi

	    echo -e " $(getVpnStatus)"

	elif [ "$HIDEME_ACTION" == "next" ] || [ "$HIDEME_ACTION" == "n" ] # Action: next
	then
	
	    if verifyConnectionIsPossible
	    then
	        CONNECT_MODE="1"
	        CONNECT_MODE_TEXT="transiently"
            if [ "$(isCurrentVpnPersistent)" != "0" ]
            then
                CONNECT_MODE="2"
                CONNECT_MODE_TEXT="persistently"
            fi
	    
	        NEW_VPN=$(nextVpnLocationId)
            
            printf '\r %b\r' "${YELLOW}${BLINK}Connecting $CONNECT_MODE_TEXT...${NC}"
            
	        connectVpn "$NEW_VPN" "$CONNECT_MODE"
	    fi
	    
	    echo -e " $(getVpnStatus)"
	
	elif [ "$HIDEME_ACTION" == "info" ] || [ "$HIDEME_ACTION" == "i" ] # Action: info
	then
	
		echo -e " $(getVpnStatus)"

	elif [ "$HIDEME_ACTION" == "locations" ] || [ "$HIDEME_ACTION" == "l" ] # Action: locations
	then
	
	    echo
		getVpnList
		echo
		
	elif [ "$HIDEME_ACTION" == "exit" ] || [ "$HIDEME_ACTION" == "e" ] # Action: exit
	then

		exit
		
	elif [ "$HIDEME_ACTION" == "dexit" ] || [ "$HIDEME_ACTION" == "x" ] # Action: dexit
	then
	
		CURRENT_VPN="$(getCurrentVpn)"
		if [ "$CURRENT_VPN" != "" ]
		then
			printf '\r %b%s%b\r' "${YELLOW}${BLINK}Disconnecting from '${BLUE}" "$CURRENT_VPN" "${YELLOW}'...${NC}"
			disconnectVpn
		fi
		
		echo -e " $(getVpnStatus)"
		exit
	
	elif [[ "$HIDEME_ACTION" =~ ^help' ' ]] || [[ "$HIDEME_ACTION" =~ ^h' ' ]] || [ "$HIDEME_ACTION" == "help" ] || [ "$HIDEME_ACTION" == "h" ] # Action: help
	then
	
		HELP_ACTION=$(echo "$HIDEME_ACTION" | sed -E 's/^h(elp)?[ ]?//g')
		helpForAction "$HELP_ACTION"

	elif [ "$HIDEME_ACTION" == "" ] # No action was specified
	then

		echo -e " ${RED}No action inserted.${NC}"

	else # Unknown action

		echo -e " ${RED}Unknown action '$HIDEME_ACTION'.${NC}"

	fi
done
