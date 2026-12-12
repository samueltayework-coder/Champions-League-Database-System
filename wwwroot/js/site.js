// Lightweight, progressive-enhancement UI interactions
document.addEventListener("DOMContentLoaded", () => {
    // 1. Tickets/Buy: Collapse new-fan inputs when an existing fan account is selected
    const fanSelect = document.getElementById("existingFanSelect");
    const newFanSection = document.getElementById("newFanSection");
    if (fanSelect && newFanSection) {
        const toggleNewFan = () => {
            const hasExisting = fanSelect.value !== "";
            newFanSection.classList.toggle("d-none", hasExisting);
        };
        fanSelect.addEventListener("change", toggleNewFan);
        toggleNewFan();
    }

    // 2. Admin/Matches: Auto-select home team's stadium when scheduling a match
    const homeTeamSelect = document.getElementById("homeTeamSelect");
    const stadiumSelect = document.getElementById("matchStadiumSelect");
    if (homeTeamSelect && stadiumSelect) {
        const syncStadium = () => {
            const opt = homeTeamSelect.options[homeTeamSelect.selectedIndex];
            const stdId = opt ? opt.getAttribute("data-stadium") : null;
            if (stdId) stadiumSelect.value = stdId;
        };
        homeTeamSelect.addEventListener("change", syncStadium);
        syncStadium();
    }

    // 3. Admin/MatchManage: Auto-select credited team when picking goal scorer or Own-goal
    const goalForm = document.getElementById("addGoalForm");
    const scorerSelect = document.getElementById("goalScorerSelect");
    const goalTeamSelect = document.getElementById("goalTeamSelect");
    const goalTypeSelect = document.getElementById("goalTypeSelect");
    if (goalForm && scorerSelect && goalTeamSelect && goalTypeSelect) {
        const homeTeamId = goalForm.getAttribute("data-home-team");
        const awayTeamId = goalForm.getAttribute("data-away-team");

        const syncCreditedTeam = () => {
            const opt = scorerSelect.options[scorerSelect.selectedIndex];
            const playerTeam = opt ? opt.getAttribute("data-team") : null;
            if (!playerTeam) return;
            if (goalTypeSelect.value === "Own-goal") {
                goalTeamSelect.value = playerTeam === homeTeamId ? awayTeamId : homeTeamId;
            } else {
                goalTeamSelect.value = playerTeam;
            }
        };

        scorerSelect.addEventListener("change", syncCreditedTeam);
        goalTypeSelect.addEventListener("change", syncCreditedTeam);
    }

    // 4. Admin/Teams: Populate Edit Team modal
    document.querySelectorAll(".edit-team-btn").forEach((btn) => {
        btn.addEventListener("click", () => {
            document.getElementById("editTeamNo").value = btn.dataset.teamNo || "";
            document.getElementById("editTeamName").value = btn.dataset.teamName || "";
            document.getElementById("editTeamCountry").value = btn.dataset.countryNo || "";
            document.getElementById("editTeamStadium").value = btn.dataset.stadiumNo || "";
        });
    });

    // 5. Admin/People: Populate Edit Player modal
    document.querySelectorAll(".edit-player-btn").forEach((btn) => {
        btn.addEventListener("click", () => {
            document.getElementById("editPlayerNo").value = btn.dataset.personNo || "";
            document.getElementById("editPlayerFirst").value = btn.dataset.firstName || "";
            document.getElementById("editPlayerLast").value = btn.dataset.lastName || "";
            document.getElementById("editPlayerNat").value = btn.dataset.nationalityNo || "";
            document.getElementById("editPlayerPos").value = btn.dataset.positionNo || "";
            document.getElementById("editPlayerHeight").value = btn.dataset.heightCm || "";
        });
    });

    // 6. Restrict fans from switching to Admin while performing an active task (form input or open task modal)
    const adminPortalLink = document.getElementById("adminPortalLink");
    if (adminPortalLink) {
        let taskLocked = false;
        const setAdminLocked = (locked) => {
            taskLocked = locked;
            adminPortalLink.classList.toggle("opacity-50", locked);
            adminPortalLink.setAttribute("aria-disabled", locked ? "true" : "false");
            adminPortalLink.title = locked ? "Complete or cancel your current task before switching to Admin." : "";
        };

        adminPortalLink.addEventListener("click", (e) => {
            if (taskLocked) {
                e.preventDefault();
            }
        });

        document.querySelectorAll('form[data-fan-task-form="true"]').forEach((form) => {
            form.addEventListener("input", () => setAdminLocked(true));
            form.addEventListener("change", () => setAdminLocked(true));
        });

        const regModal = document.getElementById("registerFanModal");
        if (regModal) {
            regModal.addEventListener("show.bs.modal", () => setAdminLocked(true));
            regModal.addEventListener("hidden.bs.modal", () => {
                const inputs = Array.from(regModal.querySelectorAll("input[type='text'], input[type='email']"));
                const hasText = inputs.some((el) => el.value.trim() !== "");
                setAdminLocked(hasText);
            });
        }
    }

    // 7. Admin/Seasons: Toggle new stadium fields when choosing an existing stadium
    const newClubStadiumSelect = document.getElementById("newClubStadiumSelect");
    const newClubStadiumFields = document.getElementById("newClubStadiumFields");
    if (newClubStadiumSelect && newClubStadiumFields) {
        const toggleStadiumFields = () => {
            newClubStadiumFields.classList.toggle("d-none", newClubStadiumSelect.value !== "");
        };
        newClubStadiumSelect.addEventListener("change", toggleStadiumFields);
        toggleStadiumFields();
    }
});
