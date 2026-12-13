document.addEventListener("DOMContentLoaded", () => {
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

    const homeTeamSelect = document.getElementById("homeTeamSelect");
    const stadiumSelect = document.getElementById("matchStadiumSelect");
    const scheduleMatchModal = document.getElementById("scheduleMatchModal");
    if (homeTeamSelect && stadiumSelect) {
        const syncStadium = () => {
            const opt = homeTeamSelect.options[homeTeamSelect.selectedIndex];
            const stdId = opt ? opt.getAttribute("data-stadium") : null;
            if (stdId) stadiumSelect.value = stdId;
        };
        homeTeamSelect.addEventListener("change", syncStadium);
        if (scheduleMatchModal) {
            scheduleMatchModal.addEventListener("show.bs.modal", syncStadium);
        }
        syncStadium();
    }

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

    document.querySelectorAll(".edit-team-btn").forEach((btn) => {
        btn.addEventListener("click", () => {
            document.getElementById("editTeamNo").value = btn.dataset.teamNo || "";
            document.getElementById("editTeamName").value = btn.dataset.teamName || "";
            document.getElementById("editTeamCountry").value = btn.dataset.countryNo || "";
            document.getElementById("editTeamStadium").value = btn.dataset.stadiumNo || "";
        });
    });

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

    const newClubStadiumSelect = document.getElementById("newClubStadiumSelect");
    const newClubStadiumFields = document.getElementById("newClubStadiumFields");
    if (newClubStadiumSelect && newClubStadiumFields) {
        const toggleStadiumFields = () => {
            newClubStadiumFields.classList.toggle("d-none", newClubStadiumSelect.value !== "");
        };
        newClubStadiumSelect.addEventListener("change", toggleStadiumFields);
        toggleStadiumFields();
    }

    document.querySelectorAll("input[data-filter-target]").forEach((input) => {
        const container = document.querySelector(input.getAttribute("data-filter-target"));
        const itemSelector = input.getAttribute("data-filter-item") || "tbody tr";
        const countSelector = input.getAttribute("data-filter-count");
        const countEl = countSelector ? document.querySelector(countSelector) : null;
        if (!container) return;

        const applyFilter = () => {
            const term = input.value.trim().toLowerCase();
            const items = container.querySelectorAll(itemSelector);
            let visible = 0;
            items.forEach((el) => {
                const text = (el.textContent || "").toLowerCase();
                const match = term === "" || text.includes(term);
                el.classList.toggle("d-none", !match);
                if (match) visible++;
            });
            if (countEl) {
                countEl.textContent = `${visible} shown`;
            }
        };

        input.addEventListener("input", applyFilter);
    });
});
